defmodule PyroManiac.DirectivesTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Directive
  alias PyroManiac.Template.Ash

  @modules Ash.directive_modules() ++ [PyroManiac.Directives.RunHandler]

  test "documentation/directives.cheatmd is up to date (mix pyro_maniac.gen.cheatsheet)" do
    assert File.read!("documentation/directives.cheatmd") == Directive.cheatsheet(),
           "documentation/directives.cheatmd is stale: run `mix pyro_maniac.gen.cheatsheet`."
  end

  test "every directive has a moduledoc with its parts and an example" do
    for module <- @modules do
      assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)

      for part <- ["**Where:**", "**Example**", "**Errors:**", "**Runtime:**", "**LiveView:**"],
          do: assert(doc =~ part, "#{inspect(module)} has no #{part}")

      assert Directive.example(module), "#{inspect(module)} has no example"
    end
  end

  test "every spec has a group of the cheatsheet and a doc" do
    groups = Keyword.keys(Directive.groups())

    for module <- @modules, spec = module.spec() do
      assert spec[:group] in groups, inspect(module)
      assert is_binary(spec[:doc]), inspect(module)
    end
  end

  test "the extension lists each module by its name, with the prefix" do
    assert Ash.prefix() == "pm"

    for module <- Ash.directive_modules(), module.spec()[:listed] do
      assert {Ash, %{attr: attr}} =
               Pyro.Template.Extension.lookup([Ash], "pm-#{module.spec()[:name]}")

      assert attr == "pm-#{module.spec()[:name]}"
    end
  end

  test "an old name is a compile error that names the new one" do
    for {old, message} <- Ash.renamed() do
      assert message =~ "`#{old}"
      assert message =~ ~r/`:pm-|`pm_/
    end

    assert {:error, [%{message: "`:as` is now `:pm-bind`."}]} =
             Pyro.Template.Parser.parse(~S|<div :as="f"></div>|, extensions: [Ash])
  end
end
