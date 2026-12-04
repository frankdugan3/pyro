defmodule Pyro.App do
  @moduledoc """
  Defines an app: the libraries its components use, its design, the
  frameworks it is emitted for and where the output goes.

      defmodule MyAppWeb.UI do
        use Pyro.App,
          libraries: [Pyro.Components],
          design: "./design.json",
          frameworks: [:solid],
          solid_output: "assets/src/components",
          template_extensions: []
      end

  An app component uses the app:

      defmodule MyAppWeb.UI.BatchCard do
        use MyAppWeb.UI, :component

        component :batch_card do
          prop :batch, {:map, [id: :string, name: :string]}

          template ~PYRO\"\"\"
          <Card title={batch.name}>...</Card>
          \"\"\"
        end
      end

  `use MyAppWeb.UI, :component` is `use Pyro.Component` with the app's
  design, libraries and template extensions, and `app: MyAppWeb.UI`:

    * the template names a library's components by their short names
      (`<Card>`); a name that two libraries have is an error, and the
      module (`<Pyro.Components.Card>`) or an alias names it;
    * the component needs no `description`, `guide` or `doc`s;
    * its `style ~CSS` reads the app's design and prefix.

  ## Options

    * `:libraries` - the `Pyro.Library` modules whose components the
      templates use;
    * `:design` - the app's design file (`Pyro.Design`), from the project
      root, or from the app's file when it starts with `./` or `../`;
    * `:frameworks` - the frameworks that the components are emitted for:
      `:solid`, `:live_view` or a `Pyro.Framework` module;
    * `:<framework>_output` - the directory of a framework's files, from
      the project root, such as `solid_output: "assets/src/components"`;
    * `:template_extensions` - the template extensions
      (`Pyro.Template.Extension`) whose directives the templates use;
    * `:functions` - the Expr functions (`Pyro.Expr.Function`) that the
      app's components call, besides the built-ins and those of the
      libraries and the template extensions: a list of function modules,
      or a module whose `functions/0` lists them (`functions: Brewery.Expr`);
    * `:extra` - for a wrapper (below), its own options, kept in the
      config.

  ## Emission

  `files/2` gives the files of the app's components for every framework
  that can emit an app (`c:Pyro.Framework.app_files/2`), and the Mix
  compiler `Mix.Tasks.Compile.Pyro` writes them:

      # mix.exs
      compilers: Mix.compilers() ++ [:pyro]

  ## Wrapping

  A package that builds on Pyro (with its own kinds of modules, such as
  pages) wraps `Pyro.App`. Its `__using__/1` uses `Pyro.App` with the
  options that it knows, keeps its own under `:extra`, and adds clauses to
  the app's `__using__/1`, which is overridable (the one way to add a kind
  or to change `:component`):

      defmodule MyFramework.App do
        defmacro __using__(opts) do
          {own, pyro} = Keyword.split(opts, [:pages])

          quote do
            use Pyro.App, unquote(Keyword.put(pyro, :extra, own))

            defmacro __using__(:page), do: MyFramework.App.page(__MODULE__)
            defmacro __using__(which), do: super(which)
          end
        end

        def page(app) do
          config = Pyro.App.config(app)
          quote do: use MyFramework.Page, app: unquote(app), pages: unquote(config.extra[:pages])
        end
      end

  `use MyAppWeb.UI, :page` then reaches the wrapper and `use MyAppWeb.UI,
  :component` still makes a component. `config/1` reads the app's
  config, including `:extra`.
  """

  defstruct [
    :module,
    :design,
    :file,
    libraries: [],
    frameworks: [],
    outputs: %{},
    template_extensions: [],
    functions: [],
    extra: []
  ]

  @frameworks %{solid: Pyro.Frameworks.Solid, live_view: Pyro.Frameworks.LiveView}
  @keys [:libraries, :design, :frameworks, :template_extensions, :functions, :extra]

  @doc false
  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts, file: __CALLER__.file] do
      @pyro_app Pyro.App.config!(__MODULE__, file, opts)

      @doc false
      def __pyro_app__, do: @pyro_app

      @doc """
      `use #{inspect(__MODULE__)}, :component` makes an app component
      (`Pyro.App`).
      """
      defmacro __using__(which), do: Pyro.App.__using_app__(__MODULE__, which, __CALLER__)

      defoverridable __using__: 1
    end
  end

  @doc false
  def __using_app__(app, :component, _caller) do
    config = config(app)

    quote do
      use Pyro.Component,
        design: unquote(config.design),
        libraries: unquote(config.libraries),
        template_extensions: unquote(config.template_extensions),
        app: unquote(app)
    end
  end

  def __using_app__(app, which, caller) do
    raise CompileError,
      file: caller.file,
      line: caller.line,
      description:
        "#{inspect(app)} makes only components: write `use #{inspect(app)}, :component`, not #{inspect(which)}."
  end

  @doc false
  def config!(module, file, opts) do
    {outputs, opts} =
      Enum.split_with(opts, fn {key, _} -> String.ends_with?(Atom.to_string(key), "_output") end)

    case Keyword.keys(opts) -- @keys do
      [] ->
        :ok

      unknown ->
        invalid!(
          module,
          file,
          "#{inspect(module)} has the unknown options #{Enum.map_join(unknown, ", ", &"`#{&1}`")}.",
          "use only #{Enum.map_join(@keys, ", ", &"`#{&1}`")} and `<framework>_output`."
        )
    end

    design =
      Keyword.get(opts, :design) ||
        invalid!(
          module,
          file,
          "#{inspect(module)} has no `design`.",
          "add `design: \"./design.json\"`."
        )

    design =
      if String.starts_with?(design, ["./", "../"]),
        do: Path.expand(design, Path.dirname(file)),
        else: design

    frameworks =
      for framework <- Keyword.get(opts, :frameworks, []) do
        Map.get(@frameworks, framework, framework)
      end

    outputs =
      Map.new(outputs, fn {key, dir} ->
        {key |> Atom.to_string() |> String.replace_suffix("_output", "") |> String.to_atom(), dir}
      end)

    %__MODULE__{
      module: module,
      file: file,
      design: design,
      libraries: Keyword.get(opts, :libraries, []),
      frameworks: frameworks,
      outputs: outputs,
      template_extensions: Keyword.get(opts, :template_extensions, []),
      functions: Keyword.get(opts, :functions, []),
      extra: Keyword.get(opts, :extra, [])
    }
  end

  defp invalid!(module, file, why, fix) do
    raise CompileError,
      file: file,
      line: 1,
      description: "#{why} Fix: #{fix} (#{inspect(module)})"
  end

  @doc "Returns true when `module` is a compiled app."
  def app?(module) when is_atom(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__pyro_app__, 0)

  def app?(_), do: false

  @doc "The config of an app: a `%Pyro.App{}`."
  def config(%__MODULE__{} = config), do: config
  def config(app) when is_atom(app), do: app.__pyro_app__()

  @doc """
  The app's design, loaded (`%Pyro.IR.Design{}`).
  """
  def design(app), do: Pyro.Design.load!(config(app).design)

  @doc """
  The library IR that an app's styles print with: the app's design, its
  prefix and its CSS functions, and no components.
  """
  def library_ir(app) do
    design = design(app)

    %Pyro.IR.Library{
      module: config(app).module,
      prefix: design.prefix,
      design: design,
      components: [],
      css_functions: design.css_functions
    }
  end

  @doc """
  The npm package of a library component for a framework (`"@acme/solid"`),
  or nil when no library of the app has the module.
  """
  def package(app, module, framework) do
    Enum.find_value(config(app).libraries, fn lib ->
      if module in Pyro.Library.Info.components(lib),
        do: Pyro.Library.Info.package(lib, framework)
    end)
  end

  @doc """
  The first library's package for a framework, which shared modules (the
  icons' type, `useFormat`, `useMessages`) come from, or nil.
  """
  def default_package(app, framework) do
    case config(app).libraries do
      [lib | _] -> Pyro.Library.Info.package(lib, framework)
      [] -> nil
    end
  end

  @doc """
  The app's components: the compiled modules (in the app module's code
  directory, and the loaded ones) whose `app:` is the app.
  """
  def components(app) do
    app = config(app).module

    beams =
      case :code.which(app) do
        path when is_list(path) ->
          path
          |> List.to_string()
          |> Path.dirname()
          |> File.ls!()
          |> Enum.filter(&String.ends_with?(&1, ".beam"))
          |> Enum.map(&(&1 |> String.replace_suffix(".beam", "") |> String.to_atom()))

        _ ->
          []
      end

    loaded = for {module, _} <- :code.all_loaded(), do: module

    (beams ++ loaded)
    |> Enum.uniq()
    |> Enum.filter(&(Pyro.Component.component?(&1) and Pyro.Component.Info.app(&1) == app))
    |> Enum.sort()
  end

  @doc """
  Every file of the app's components (`components/1`, or `modules`), for
  each framework of the app that emits apps: `[{path, contents}]`, the
  path in the framework's output directory (`:<framework>_output`).

  A framework without `app_files/2`, or without an output directory, adds
  nothing. Two components with the same file name are an error.
  """
  def files(app, modules \\ nil) do
    config = config(app)
    modules = modules || components(config)
    irs = Enum.map(modules, &Pyro.Component.Info.ir/1)

    for framework <- config.frameworks,
        Code.ensure_loaded?(framework),
        function_exported?(framework, :app_files, 2),
        dir = Map.get(config.outputs, framework.name()),
        dir != nil,
        {path, contents} <- framework.app_files(config, irs),
        do: {Path.join(dir, path), IO.iodata_to_binary(contents)}
  end
end
