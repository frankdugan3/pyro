defmodule Pyro.Expr.Function do
  @moduledoc """
  A function of Expr (template expressions), as Ash's custom expressions:
  a module with the function's name, the types of its arguments and of
  its result, an Elixir implementation, a TypeScript implementation, and
  examples that the tests run on both targets.

      defmodule Brewery.Expr.Plato do
        use Pyro.Expr.Function,
          name: :plato,
          args: [gravity: :float],
          returns: :float,
          doc: "Degrees Plato of a specific gravity."

        # Compared with a tolerance, since floats are printed by `format`.
        examples [{[1.050], 12.39}, {[1.0], 0.0}]

        def elixir(g), do: -616.868 + 1111.14 * g - 630.272 * g * g + 135.997 * g * g * g

        def typescript, do: ~S\"\"\"
        (g: number): number => -616.868 + 1111.14 * g - 630.272 * g * g + 135.997 * g * g * g
        \"\"\"
      end

  A template calls it by its name: `{format(plato(b.actual_og), :number)}`.

  ## Options

    * `:name` - the name in Expr, snake_case, with an optional `?` at the
      end. TypeScript names it in camelCase without the `?`
      (`starts_with?` is `startsWith`);
    * `:args` - the arguments, `[name: type]`, in the order of the call;
    * `:returns` - the type of the result;
    * `:doc` - one or more sentences for the docs and tools;
    * `:typed_args` - arguments that the call does not write, `[name:
      type]`, given at compile time from the typed arguments by
      `typed_args/1` (below), after the written ones.

  The types are those of Expr (`Pyro.Template.Types`), and type
  variables: `{:var, :t}` takes the type that the call gives, and
  `{:var, :t, constraint}` one that fits `constraint`, such as a map
  with at least some fields. A variable in the result is the type that
  the call gave it:

      args: [items: {:list, {:var, :t, {:map, [offset: :integer, span: :integer]}}}],
      returns: {:list, {:map, [item: {:var, :t}, lane: :integer]}}

  ## Implementations

  `elixir/n` takes the arguments in order. A library's LiveView output
  does not depend on Pyro, so the generated package gets a copy of the
  module's code (everything but `use`, `examples`, `typescript/0` and the
  docs): the Elixir implementation uses only Elixir, its own module and
  the generated package's dependencies.

  `typescript/0` returns the source of a TypeScript function expression,
  usually an arrow function, which the Solid output exports once per
  package (or app) from `functions.ts`. It uses no imports.

  Values are those of the templates: a string, an integer, a float, a
  boolean, `nil` (`undefined` in TypeScript), an enum value (a string in
  both targets), a list, a map with atom keys (an object with camelCase
  keys), a date (an ISO string such as `"2026-11-12"`). A function that
  gives different results in the targets is the author's to avoid; the
  shared examples catch it.

  ## Typed arguments

  A function whose result depends on what its arguments are, and not
  only on their values (an extension's `text(value)`, which writes a date
  as a date and an enum value by its label), declares `:typed_args` and
  defines `typed_args/1`. It gets the typed arguments of the call (the
  terms of `Pyro.Template.Types`, whose type is
  `Pyro.Template.Types.type_of/1`) and returns the values of the typed
  arguments, in order: strings, numbers, booleans, nil, or lists of them.
  Both implementations take them after the written arguments, and so do
  the examples:

      use Pyro.Expr.Function,
        name: :shown,
        args: [value: {:var, :t}],
        typed_args: [kind: :string],
        returns: :string,
        doc: "The value as text."

      def typed_args([value]), do: [if(Pyro.Template.Types.type_of(value) == :boolean, do: "boolean", else: "other")]

  `typed_args/1` runs only at compile time: a package's copy leaves it out.

  ## Examples

  `examples [{[argument, ...], result}, ...]` give the results of calls.
  `failures/1` runs them on the Elixir implementation and on the copy that
  a library's package gets, for an app's or a library's tests:

      assert Pyro.Expr.Function.failures(Brewery.Expr.Plato) == []

  A library's LiveView package tests its copies with them
  (`test/functions_test.exs`), and Pyro's tests run the built-ins' on both
  targets. Floats compare with a tolerance of `0.01`.

  ## Registering

  A function is in scope where it is listed: `use Pyro.Library,
  functions: [...]` (the library's components list it too, with `use
  Pyro.Component, functions: [...]`), `use Pyro.App, functions: [...]`
  (the app's components and the functions of its libraries), and a
  template extension's `c:Pyro.Template.Extension.functions/0`. A library
  or an app keeps its list in one module whose `functions/0` returns it,
  and names that module instead of the list (`use Pyro.Component,
  functions: Brewery.Expr`; `Pyro.Expr.Functions.modules/1`). The
  built-ins (`Pyro.Expr.Functions`) are always in scope. Two functions of
  one name, or a function with the name of a built-in or of a form of
  Expr, are a compile error.
  """

  alias Pyro.IR.Names

  defstruct [
    :name,
    :module,
    :doc,
    :returns,
    :elixir_source,
    args: [],
    typed_args: [],
    examples: []
  ]

  @scalar [:string, :boolean, :integer, :float, :decimal, :icon, :id]

  # The forms of Expr whose names a function cannot take.
  @reserved ~w(not in if slotted? target_value target_checked format format_bytes format_date
               format_time format_range local_zone local_day local_minutes uid detail handled?
               param id_of msg preferences value_of checked_of rem div min max abs variant_icon
               variant_prefix emit controller)a

  @doc false
  def reserved, do: @reserved

  defmacro __using__(opts) do
    quote do
      Module.put_attribute(__MODULE__, :pyro_function_opts, unquote(opts))
      Module.register_attribute(__MODULE__, :pyro_function_examples, accumulate: false)
      Module.put_attribute(__MODULE__, :pyro_function_examples, [])
      Module.put_attribute(__MODULE__, :pyro_function_line, __ENV__.line)
      @before_compile Pyro.Expr.Function
      import Pyro.Expr.Function, only: [examples: 1]
    end
  end

  @doc "The examples of the function: `[{[argument, ...], result}]`."
  defmacro examples(list) do
    quote do: Module.put_attribute(__MODULE__, :pyro_function_examples, unquote(list))
  end

  @doc false
  defmacro __before_compile__(env) do
    opts = Module.get_attribute(env.module, :pyro_function_opts)
    examples = Module.get_attribute(env.module, :pyro_function_examples)

    case problem(opts, examples, env.module) do
      nil ->
        :ok

      why ->
        raise CompileError,
          file: env.file,
          line: Module.get_attribute(env.module, :pyro_function_line),
          description: "#{inspect(env.module)}: #{why}"
    end

    args = opts[:args] || []

    spec = %__MODULE__{
      name: opts[:name],
      module: env.module,
      doc: String.trim(opts[:doc]),
      args: args,
      typed_args: opts[:typed_args] || [],
      returns: opts[:returns],
      examples: examples,
      elixir_source: elixir_source(env)
    }

    quote do
      @doc false
      def __pyro_function__, do: unquote(Macro.escape(spec))
    end
  end

  # The first thing wrong with the options, the implementations or the
  # examples, or nil.
  defp problem(opts, examples, module) do
    args = opts[:args] || []
    typed_args = opts[:typed_args] || []
    arity = length(args) + if(Keyword.keyword?(typed_args), do: length(typed_args), else: 0)

    Enum.find_value(
      [
        fn -> name_problem(opts[:name]) end,
        fn -> args_problem(args) end,
        fn -> typed_args_problem(typed_args, module) end,
        fn -> returns_problem(opts[:returns], args) end,
        fn -> doc_problem(opts[:doc]) end,
        fn -> implementation_problem(module, arity) end,
        fn -> examples_problem(examples, arity) end
      ],
      & &1.()
    )
  end

  defp name_problem(name) when name in @reserved,
    do: "`#{name}` is a form of Expr, so a function cannot have its name."

  defp name_problem(name) do
    unless is_atom(name) and name != nil and
             Regex.match?(~r/^[a-z][a-z0-9_]*\??$/, Atom.to_string(name)),
           do: "`name:` is a snake_case atom, with an optional `?` at the end, such as `:plato`."
  end

  defp args_problem(args) do
    if Keyword.keyword?(args),
      do: Enum.find_value(args, &arg_problem/1),
      else: "`args:` is a keyword list of names and types, such as `[gravity: :float]`."
  end

  defp typed_args_problem([], _module), do: nil

  defp typed_args_problem(typed_args, module) do
    cond do
      not Keyword.keyword?(typed_args) ->
        "`typed_args:` is a keyword list of names and types, such as `[kind: :string]`."

      why = Enum.find_value(typed_args, &arg_problem/1) ->
        why

      not Module.defines?(module, {:typed_args, 1}, :def) ->
        "it has `typed_args:`, but no `def typed_args/1`, which gives their values from the typed arguments of a call."

      true ->
        nil
    end
  end

  defp arg_problem({arg, type}) do
    if why = type_error(type), do: "the type of the argument `#{arg}` #{why}"
  end

  defp returns_problem(nil, _args), do: "`returns:` gives the type of the result."

  defp returns_problem(returns, args) do
    free = vars(returns) -- (args |> Keyword.values() |> vars())

    cond do
      why = type_error(returns) -> "`returns:` #{why}"
      free != [] -> "`returns:` has the type variables #{inspect(free)}, which no argument binds."
      true -> nil
    end
  end

  defp doc_problem(doc) do
    unless is_binary(doc) and doc != "",
      do: "`doc:` describes the function in a sentence or more."
  end

  defp implementation_problem(module, arity) do
    cond do
      not Module.defines?(module, {:elixir, arity}, :def) ->
        "it has no `def elixir/#{arity}`, the Elixir implementation of its #{arity} arguments."

      not Module.defines?(module, {:typescript, 0}, :def) ->
        "it has no `def typescript/0`, which returns the source of the TypeScript implementation."

      true ->
        nil
    end
  end

  defp examples_problem(examples, arity) do
    unless is_list(examples) and
             Enum.all?(
               examples,
               &match?({args, _} when is_list(args) and length(args) == arity, &1)
             ),
           do:
             "`examples` is a list of `{[argument, ...], result}`, each with #{arity} arguments."
  end

  @doc "Returns true when `module` is a compiled function (`use Pyro.Expr.Function`)."
  def function?(module) when is_atom(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__pyro_function__, 0)

  def function?(_), do: false

  @doc "The `%Pyro.Expr.Function{}` of a function module."
  def spec(module) when is_atom(module), do: module.__pyro_function__()

  @doc "The TypeScript source of a function, trimmed."
  def typescript(%__MODULE__{module: module}), do: String.trim(module.typescript())

  @doc "The name of a function in TypeScript: `starts_with?` is `startsWith`."
  def ts_name(%__MODULE__{name: name}), do: ts_name(name)

  def ts_name(name) when is_atom(name),
    do: name |> Atom.to_string() |> String.trim_trailing("?") |> Names.camel()

  @doc "The module of a function in a generated LiveView package: `DateAdd`, `StartsWith`."
  def module_name(%__MODULE__{name: name}),
    do: name |> Atom.to_string() |> String.trim_trailing("?") |> Macro.camelize()

  @doc """
  The examples of a function that its Elixir implementation, or the copy
  that a library's LiveView package gets, does not give:
  `[{:elixir | :copy, args, expected, got}]`. An empty list passes.
  """
  def failures(module) when is_atom(module) do
    spec = spec(module)
    copy = copy_module(spec)

    try do
      for {target, impl} <- [elixir: module, copy: copy],
          {args, want} <- spec.examples,
          got = run(impl, args),
          not same?(got, want),
          do: {target, args, want, got}
    after
      if copy != module do
        :code.purge(copy)
        :code.delete(copy)
      end
    end
  end

  defp copy_module(%__MODULE__{elixir_source: nil, module: module}), do: module

  defp copy_module(spec) do
    copy =
      Module.concat([
        Pyro.Expr.Function.Copy,
        "#{module_name(spec)}#{System.unique_integer([:positive])}"
      ])

    Code.compile_string(
      "defmodule #{inspect(copy)} do\n#{spec.elixir_source}\nend",
      "#{inspect(spec.module)} (copy)"
    )

    copy
  end

  defp run(impl, args) do
    apply(impl, :elixir, args)
  rescue
    e -> {:raised, Exception.message(e)}
  end

  defp same?(got, want) when is_float(want) and is_number(got), do: abs(got - want) <= 0.01
  defp same?(got, want), do: got == want

  # Types -------------------------------------------------------------------------

  @doc false
  def type_error(t) when t in @scalar, do: nil
  def type_error({:list, t}), do: type_error(t)
  def type_error({:optional, t}), do: type_error(t)
  def type_error({:var, name}) when is_atom(name), do: nil
  def type_error({:var, name, constraint}) when is_atom(name), do: type_error(constraint)

  def type_error({:enum, [_ | _] = values}),
    do: if(Enum.all?(values, &is_atom/1), do: nil, else: "has enum values that are not atoms.")

  def type_error({:map, [_ | _] = fields}) do
    if Keyword.keyword?(fields),
      do: Enum.find_value(fields, fn {_, t} -> type_error(t) end),
      else: "is a map whose fields are not `[name: type]`."
  end

  def type_error(t),
    do:
      "is #{inspect(t)}, which is not a type of Expr: :string, :boolean, :integer, :float, :decimal, :icon, :id, {:enum, [...]}, {:list, t}, {:map, [...]}, {:optional, t} or {:var, name}."

  @doc false
  def vars({:var, name}), do: [name]
  def vars({:var, name, c}), do: [name | vars(c)]
  def vars({:list, t}), do: vars(t)
  def vars({:optional, t}), do: vars(t)
  def vars({:map, fields}), do: Enum.flat_map(fields, fn {_, t} -> vars(t) end)
  def vars(list) when is_list(list), do: Enum.flat_map(list, &vars/1)
  def vars(_), do: []

  # The Elixir source --------------------------------------------------------------

  # The code of the module, as written, but `use`, `examples`,
  # `typescript/0` and the docs: what a generated package copies.
  defp elixir_source(env) do
    with {:ok, source} <- File.read(env.file),
         {:ok, ast} <- Sourceror.parse_string(source),
         body when body != nil <- nested_body(ast, [], env.module) do
      body
      |> Enum.reject(&dropped?/1)
      |> then(&{:__block__, [], &1})
      # No formatter options: Pyro.Formatter may not be compiled yet.
      |> Sourceror.to_string(locals_without_parens: [])
    else
      _ -> nil
    end
  end

  # The statements of the module's `defmodule`, also one nested in another
  # (`defmodule A do defmodule B`).
  defp nested_body({:defmodule, _, [alias, [{_, body}]]}, parents, module) do
    parents = parents ++ [alias_name(alias)]

    if Module.concat(parents) == module,
      do: statements(body),
      else: body |> statements() |> Enum.find_value(&nested_body(&1, parents, module))
  end

  defp nested_body({:__block__, _, list}, parents, module),
    do: Enum.find_value(list, &nested_body(&1, parents, module))

  defp nested_body(_, _, _), do: nil

  defp alias_name({:__aliases__, _, parts}), do: Module.concat(parts)
  defp alias_name(atom) when is_atom(atom), do: atom

  defp statements({:__block__, _, list}), do: list
  defp statements(one), do: [one]

  defp dropped?({:use, _, [{:__aliases__, _, [:Pyro, :Expr, :Function]} | _]}), do: true
  defp dropped?({:examples, _, _}), do: true
  defp dropped?({kind, _, [{:typed_args, _, _} | _]}) when kind in [:def, :defp], do: true
  defp dropped?({:@, _, [{attr, _, _}]}) when attr in [:moduledoc, :doc, :impl], do: true
  defp dropped?({kind, _, [{:typescript, _, _} | _]}) when kind in [:def, :defp], do: true

  defp dropped?({kind, _, [{:when, _, [{:typescript, _, _} | _]} | _]})
       when kind in [:def, :defp],
       do: true

  defp dropped?({kind, _, [{:when, _, [{:typed_args, _, _} | _]} | _]})
       when kind in [:def, :defp],
       do: true

  defp dropped?(_), do: false
end
