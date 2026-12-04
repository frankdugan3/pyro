defmodule Pyro.AppTest.Framework do
  @moduledoc false
  # A framework whose app files list the components, for `Pyro.App.files/2`.
  @behaviour Pyro.Framework

  @impl true
  def name, do: :fake

  @impl true
  def emitters, do: []

  @impl true
  def check(_library), do: []

  @impl true
  def app_files(app, components) do
    for c <- components, do: {"#{c.name}.txt", "#{inspect(app.module)} #{c.name}\n"}
  end
end

defmodule Pyro.AppTest.UI do
  @moduledoc false
  use Pyro.App,
    libraries: [Pyro.TestApp.Library],
    design: "../support/app/design.json",
    frameworks: [Pyro.AppTest.Framework, :solid],
    fake_output: "out/fake",
    extra: [pages: true]
end

defmodule Pyro.AppTest.Wrapper do
  @moduledoc false
  # A package that wraps `Pyro.App`, as its moduledoc shows: its own
  # option (`pages`) in `:extra`, and a kind of module of its own.
  defmacro __using__(opts) do
    {own, pyro} = Keyword.split(opts, [:pages])

    quote do
      use Pyro.App, unquote(Keyword.put(pyro, :extra, own))

      defmacro __using__(:page) do
        pages = Pyro.App.config(__MODULE__).extra[:pages]
        quote do: def(pages, do: unquote(pages))
      end

      defmacro __using__(which), do: super(which)
    end
  end
end

defmodule Pyro.AppTest.WrappedUI do
  @moduledoc false
  use Pyro.AppTest.Wrapper,
    libraries: [Pyro.TestApp.Library],
    design: "../support/app/design.json",
    pages: [:batches]
end

defmodule Pyro.AppTest.Page do
  @moduledoc false
  use Pyro.AppTest.WrappedUI, :page
end

defmodule Pyro.AppTest.Badge do
  @moduledoc false
  use Pyro.AppTest.WrappedUI, :component

  component :wrapped_badge do
    prop :label, :string, default: ""
    template ~PYRO"<span>{label}</span>"
  end
end

defmodule Pyro.AppTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Compile.Pyro, as: Compiler
  alias Pyro.AppTest.Page

  @app Pyro.TestApp.UI

  describe "Pyro.App" do
    test "keeps its config" do
      config = Pyro.App.config(Pyro.AppTest.UI)
      assert config.design == Path.expand("../support/app/design.json", __DIR__)
      assert config.frameworks == [Pyro.AppTest.Framework, Pyro.Frameworks.Solid]
      assert config.outputs == %{fake: "out/fake"}
      assert config.extra == [pages: true]
      assert Pyro.App.app?(Pyro.AppTest.UI)
      refute Pyro.App.app?(Pyro.TestApp.Library)
    end

    # `Pyro.TestApp.BatchRow` has no description, guide or docs.
    test "its components need no documentation and know their app" do
      assert Pyro.Component.Info.app(Pyro.TestApp.BatchRow) == @app
      assert Pyro.Component.Info.ir(Pyro.TestApp.BatchRow).description == nil
      assert Pyro.Component.Info.design(Pyro.TestApp.BatchRow) == Pyro.App.config(@app).design
    end

    test "finds its components" do
      assert Pyro.App.components(@app) == [Pyro.TestApp.BatchList, Pyro.TestApp.BatchRow]
    end

    test "the package of a library component" do
      assert Pyro.App.package(@app, Pyro.Exemplars.Entries, :solid) == "@exemplars/solid"
      assert Pyro.App.package(@app, Pyro.Exemplars.Leaf, :solid) == nil
      assert Pyro.Library.Info.package(Pyro.TestApp.Library, :solid) == "@exemplars/solid"
    end

    # Pyro.Frameworks.Solid is not loaded in pyro's tests: it adds nothing.
    test "gives the files of each framework in its output" do
      assert Pyro.App.files(Pyro.AppTest.UI, [Pyro.TestApp.BatchRow]) == [
               {"out/fake/batch_row.txt", "Pyro.AppTest.UI batch_row\n"}
             ]
    end

    test "a wrapper adds its own kinds of modules and keeps its options" do
      assert Page.pages() == [:batches]
      assert Pyro.App.config(Pyro.AppTest.WrappedUI).extra == [pages: [:batches]]
      assert Pyro.Component.Info.app(Pyro.AppTest.Badge) == Pyro.AppTest.WrappedUI
    end

    test "an unknown option is an error" do
      assert_raise CompileError, ~r/unknown options `colors`/, fn ->
        Code.compile_string("""
        defmodule Pyro.AppTest.Bad do
          use Pyro.App, design: "x.json", colors: []
        end
        """)
      end
    end
  end

  describe "the compiler" do
    @describetag :tmp_dir

    test "writes changed files, deletes stale ones and keeps a manifest", %{tmp_dir: dir} do
      manifest = Path.join(dir, "compile.pyro")
      a = Path.join(dir, "out/a.tsx")
      b = Path.join(dir, "out/b.tsx")

      assert {:ok, [^a, ^b], []} = Compiler.write([{a, "a"}, {b, "b"}], manifest)
      assert File.read!(a) == "a"
      assert {:noop, [], []} = Compiler.write([{a, "a"}, {b, "b"}], manifest)

      assert {:ok, [^a], [^b]} = Compiler.write([{a, "a2"}], manifest)
      assert File.read!(a) == "a2"
      refute File.exists?(b)
      refute File.exists?(a <> ".pyro-tmp")
    end

    test "collects every app's files, or the errors" do
      # Pyro.AppTest.UI has no components of its own.
      assert {:ok, []} = Compiler.collect([Pyro.AppTest.UI])

      assert {:error, [%Mix.Task.Compiler.Diagnostic{message: message}]} =
               Compiler.collect([Pyro.AppTest.NoSuchApp])

      assert message =~ "Pyro.AppTest.NoSuchApp"
    end
  end
end
