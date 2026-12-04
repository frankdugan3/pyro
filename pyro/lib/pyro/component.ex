defmodule Pyro.Component do
  @moduledoc """
  Defines a Pyro component with the `Pyro.Component.Dsl` extension.

      defmodule MyApp.Components.Badge do
        use Pyro.Component, design: "design.json"

        component :badge do
          description "A short status label."
          guide "Use it for counts and states. Do not use it for actions."
          slot :inner_block, doc: "The label."

          template ~PYRO\"\"\"
          <span><:slot /></span>
          \"\"\"
        end
      end

  `use Pyro.Component` imports the `~PYRO` and `~CSS` sigils.

  An app's components use their app module instead (`use MyAppWeb.UI,
  :component`, `Pyro.App`), which sets `design:`, `libraries:`,
  `template_extensions:` and `app:`.
  """

  use Spark.Dsl,
    default_extensions: [extensions: [Pyro.Component.Dsl]],
    opt_schema: [
      design: [
        type: :string,
        required: true,
        doc:
          "The design file that the styles read (`Pyro.Design`), from the project root, or from the source file's directory when it starts with `./` or `../`."
      ],
      template_extensions: [
        type: {:list, :atom},
        default: [],
        doc:
          "The template extensions whose directives the `~PYRO` templates may use (`Pyro.Template.Extension`)."
      ],
      libraries: [
        type: {:list, :atom},
        default: [],
        doc:
          "The `Pyro.Library` modules whose components the templates name by their short names (`<DataTable>`)."
      ],
      functions: [
        type: {:or, [:atom, {:list, :atom}]},
        default: [],
        doc:
          "The Expr functions (`Pyro.Expr.Function`) that the templates and helpers call, besides the built-ins and those of the app, its libraries and the template extensions: a list of function modules, or a module whose `functions/0` lists them (`functions: Brewery.Expr`, `Pyro.Expr.Functions.modules/1`). A library's component names its library's functions here."
      ],
      app: [
        type: :atom,
        doc:
          "The app module (`Pyro.App`) of an app component, which `use MyAppWeb.UI, :component` sets. An app component needs no `description`, `guide` or `doc`s."
      ]
    ]

  @impl Spark.Dsl
  def handle_opts(opts) do
    quote bind_quoted: [
            design: opts[:design],
            app: opts[:app],
            extensions: opts[:template_extensions] || [],
            functions: opts[:functions] || []
          ] do
      design =
        if String.starts_with?(design, ["./", "../"]),
          do: Path.expand(design, Path.dirname(__ENV__.file)),
          else: design

      @external_resource Path.expand(design)
      @persist {:pyro_design, design}
      @persist {:pyro_app, app}
      @persist {:pyro_template_extensions, extensions}
      @persist {:pyro_functions, functions}
      @persist {:pyro_use_location, Pyro.Dsl.Error.source_location(__ENV__.file, __ENV__.line)}
    end
  end

  @impl Spark.Dsl
  def handle_before_compile(_opts) do
    quote do
      @doc false
      def __pyro_component__, do: true
    end
  end

  @doc false
  defmacro __using__(opts) do
    super_ast = super(opts)

    # The `~PYRO` sigil reads the template extensions when it expands
    # (`Pyro.Template.Sigil`), before the module body runs.
    if is_list(opts) and Module.open?(__CALLER__.module) do
      extensions =
        opts |> Keyword.get(:template_extensions, []) |> Enum.map(&Macro.expand(&1, __CALLER__))

      Module.put_attribute(__CALLER__.module, :pyro_template_extensions, extensions)

      libraries =
        opts |> Keyword.get(:libraries, []) |> Enum.map(&Macro.expand(&1, __CALLER__))

      Module.put_attribute(__CALLER__.module, :pyro_libraries, libraries)
    end

    quote do
      import Pyro.Template.Sigil, only: [sigil_PYRO: 2]
      import Pyro.CSS.Sigil, only: [sigil_CSS: 2]
      unquote(super_ast)
      # `component` takes a bare `slide` in a `motion` (see `component/2`).
      import Pyro.Component.Dsl, only: []
      import Pyro.Component, only: [component: 1, component: 2]
    end
  end

  @doc """
  The `component` section (`Pyro.Component.Dsl`), with the component's name
  as its argument: `component :button do ... end`.

  In a `motion`, a bare `slide` (without a block) is `slide()`: Elixir
  reads a bare name as a variable, so it becomes the call before the
  section expands.
  """
  defmacro component(name, [{:do, block}]) when is_atom(name) do
    {stmts, meta} = statements(block)

    case Enum.find(stmts, &match?({:name, _, [_]}, &1)) do
      nil ->
        :ok

      {:name, m, _} ->
        raise CompileError,
          file: __CALLER__.file,
          line: m[:line] || __CALLER__.line,
          description:
            "the name of a component is the argument of `component`, not `name` inside it: write `component #{inspect(name)} do`."
    end

    section(do: {:__block__, meta, [{:name, [line: __CALLER__.line], [name]} | stmts]})
  end

  defmacro component(name, _opts) do
    raise CompileError,
      file: __CALLER__.file,
      line: __CALLER__.line,
      description:
        "the name of a component is an atom: `component :button do`, not `component #{Macro.to_string(name)} do`."
  end

  @doc false
  defmacro component(_body) do
    raise CompileError,
      file: __CALLER__.file,
      line: __CALLER__.line,
      description: "a component needs its name as the argument: write `component :button do`."
  end

  defp statements({:__block__, meta, stmts}), do: {stmts, meta}
  defp statements(nil), do: {[], []}
  defp statements(stmt), do: {[stmt], []}

  defp section(body) do
    body =
      Macro.prewalk(body, fn
        {:motion, meta, args} when is_list(args) ->
          {:motion, meta, bare_calls(args)}

        # The keyword form of `reorder` (before `reorder name do ... end`)
        # comes to the section as a name, which BuildIR reports with the
        # new form.
        {name, meta, [[{_, _} | _] = opts]} when name in [:reorder, :roving] ->
          if Keyword.keyword?(opts),
            do: {name, meta, [{:__keyword__, opts}]},
            else: {name, meta, [opts]}

        other ->
          other
      end)

    quote do
      require Pyro.Component.Dsl
      Pyro.Component.Dsl.component(unquote(body))
    end
  end

  defp bare_calls(ast) do
    Macro.prewalk(ast, fn
      {name, meta, ctx} when name in [:slide] and is_atom(ctx) -> {name, meta, []}
      other -> other
    end)
  end

  @doc "Returns true when `module` is a compiled Pyro component."
  def component?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__pyro_component__, 0)
  end

  def component?(_), do: false
end
