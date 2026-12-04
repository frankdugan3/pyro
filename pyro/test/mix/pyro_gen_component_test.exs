defmodule Pyro.Test.GenLibrary do
  @moduledoc false
  use Pyro.Library, design: "test/support/design.json", components: [String]
  description "A library."
  guide "It takes the generated components."
end

defmodule Mix.Tasks.Pyro.Gen.ComponentTest do
  use ExUnit.Case, async: false

  import Igniter.Test

  alias Pyro.Component.Info

  @library """
  defmodule Pyro.Test.GenLibrary do
    use Pyro.Library, design: "test/support/design.json", components: [String]
    description "A library."
    guide "It takes the generated components."
  end
  """

  # A user project imports the DSL formatter config from Pyro. The virtual
  # project gets the same `locals_without_parens`, so its output matches.
  defp formatter do
    {config, _} = Code.eval_file(Path.expand("../../.formatter.exs", __DIR__))
    locals = config |> Keyword.fetch!(:export) |> Keyword.fetch!(:locals_without_parens)

    inspect(
      [
        inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"],
        locals_without_parens: locals
      ],
      limit: :infinity
    )
  end

  defp project do
    test_project(
      files: %{
        "lib/pyro/test/gen_library.ex" => @library,
        ".formatter.exs" => formatter()
      }
    )
  end

  defp run(args), do: Igniter.compose_task(project(), "pyro.gen.component", args)

  defp source(project, path),
    do: project.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)

  # A component file in a temporary directory, compiled.
  defp compile_tmp(text) do
    dir = Path.join(System.tmp_dir!(), "pyro-gen-component-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    file = Path.join(dir, "component.ex")
    File.write!(file, text)
    Code.compile_file(file)
  end

  test "creates a component in the current DSL that reads the library design and adds it to the library" do
    project =
      run([
        "Pyro.Test.GenCard",
        "--library",
        "Pyro.Test.GenLibrary",
        "--description",
        "A box for content."
      ])

    assert_creates(project, "lib/pyro/test/gen_card.ex")

    assert source(project, "lib/pyro/test/gen_library.ex") =~
             "components: [String, Pyro.Test.GenCard]"

    source = source(project, "lib/pyro/test/gen_card.ex")
    assert source =~ ~s|use Pyro.Component, design: "test/support/design.json"|
    assert source =~ "component :gen_card do"
    assert source =~ ~s(description "A box for content.")
    assert source =~ "template ~PYRO"
    assert source =~ "<:slot />"
    assert source =~ ":host {"
    assert source =~ "story :default"
    refute source =~ "shadow"

    # The generated source compiles and passes every component check.
    [{module, _}] = Code.compile_string(source, "gen_card.ex")
    ir = Info.ir(module)
    assert ir.name == :gen_card
    assert Enum.map(ir.slots, & &1.name) == [:inner_block]
    assert Enum.map(ir.stories, & &1.name) == [:default]
  end

  test "copies an existing component under a new name" do
    compile_tmp("""
    defmodule Pyro.Test.GenOriginal do
      use Pyro.Component, design: "test/support/design.json"

      component :gen_original do
        description "An original component."
        guide "Copy it in tests."

        slot :inner_block, required?: true, doc: "The content."

        template ~PYRO\"\"\"
        <div><:slot /></div>
        \"\"\"
      end
    end
    """)

    project =
      run([
        "Pyro.Test.GenCopied",
        "--from",
        "Pyro.Test.GenOriginal",
        "--library",
        "Pyro.Test.GenLibrary"
      ])

    source = source(project, "lib/pyro/test/gen_copied.ex")
    assert source =~ "defmodule Pyro.Test.GenCopied do"
    assert source =~ "component :gen_copied do"
    assert source =~ "slot :inner_block, required?: true"
  end

  test "refuses to copy a component that shares its file with other modules" do
    compile_tmp("""
    defmodule Pyro.Test.GenShared do
      use Pyro.Component, design: "test/support/design.json"

      component :gen_shared do
        description "A component beside another module."
        guide "It cannot be copied."

        template ~PYRO\"\"\"
        <div></div>
        \"\"\"
      end
    end

    defmodule Pyro.Test.GenSharedOther do
    end
    """)

    run([
      "Pyro.Test.GenCopied2",
      "--from",
      "Pyro.Test.GenShared",
      "--library",
      "Pyro.Test.GenLibrary"
    ])
    |> assert_has_issue(
      "Pyro.Test.GenShared is not a Pyro component with one module in its file, so it cannot be copied."
    )
  end

  test "rejects names that are not snake_case" do
    run(["Pyro.Test.GenBad", "--name", "BadName", "--library", "Pyro.Test.GenLibrary"])
    |> assert_has_issue(
      ~s(The name "BadName" is not snake_case, such as `card` or `date_picker`.)
    )
  end

  test "has no --shadow option" do
    schema = Mix.Tasks.Pyro.Gen.Component.info([], nil).schema
    refute Keyword.has_key?(schema, :shadow)
  end
end
