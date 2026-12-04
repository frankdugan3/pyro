defmodule Pyro.Formatter.Dsl do
  @moduledoc """
  Removes the parentheses from Pyro DSL calls in `.ex` and `.exs` files.

  The Elixir formatter does not add parentheses to a call in
  `locals_without_parens`, but it keeps parentheses that the source already
  has. `Spark.Formatter` removes them only from the entities it can find by
  name, so it stops at element macros such as `button do ... end`. This kind
  goes into every `do` block of a module that uses `Pyro.Component`,
  `Pyro.Design` or `Pyro.Library`, element macros included.

  It changes a call only when the call is a statement in a `do` block and its
  name and arity are in `locals_without_parens`. Arguments keep their
  parentheses, so `on(:click, emit(:press))` becomes `on :click, emit(:press)`.
  It does not go into `def`, `defp`, `defmacro`, `defmacrop` or `quote`.
  """

  @behaviour Pyro.Formatter.Kind

  @dsl_modules [[:Pyro, :Component], [:Pyro, :Design], [:Pyro, :Library]]
  @skip [:def, :defp, :defmacro, :defmacrop, :defmodule, :quote]

  @impl Pyro.Formatter.Kind
  def features, do: [extensions: [".ex", ".exs"]]

  @impl Pyro.Formatter.Kind
  def format(source, opts) do
    format_opts = Keyword.delete(opts, :plugins)
    lwp = Keyword.get(opts, :locals_without_parens, [])

    source
    |> remove_parens(lwp, format_opts)
    |> Code.format_string!(format_opts)
    |> IO.iodata_to_binary()
    |> Kernel.<>("\n")
  end

  defp remove_parens(source, [], _opts), do: source

  defp remove_parens(source, lwp, opts) do
    case Sourceror.parse_string(source) do
      {:ok, ast} ->
        case module_patches(ast, lwp, opts) do
          [] -> source
          patches -> Sourceror.patch_string(source, patches)
        end

      {:error, _} ->
        source
    end
  end

  defp module_patches(ast, lwp, opts) do
    {_, patches} =
      Macro.prewalk(ast, [], fn
        {:defmodule, _, [_, [{{:__block__, _, [:do]}, body}]]} = node, acc ->
          statements = statements(body)

          if Enum.any?(statements, &dsl_use?/1) do
            {node, acc ++ Enum.flat_map(statements, &statement_patches(&1, lwp, opts))}
          else
            {node, acc}
          end

        node, acc ->
          {node, acc}
      end)

    patches
  end

  defp statements({:__block__, _, exprs}) when is_list(exprs), do: exprs
  defp statements(expr), do: [expr]

  defp dsl_use?({:use, _, [{:__aliases__, _, parts} | _]}), do: parts in @dsl_modules
  defp dsl_use?(_), do: false

  defp statement_patches({name, _, _}, _lwp, _opts) when name in @skip, do: []

  defp statement_patches({name, meta, args} = node, lwp, opts)
       when is_atom(name) and is_list(args) do
    if parens?(name, meta, args, lwp) do
      [
        %{
          range: Sourceror.get_range(node, include_comments: true),
          change: Sourceror.to_string(strip(node, lwp), opts)
        }
      ]
    else
      args |> do_blocks() |> Enum.flat_map(&statement_patches(&1, lwp, opts))
    end
  end

  defp statement_patches(_node, _lwp, _opts), do: []

  defp parens?(name, meta, args, lwp) do
    Keyword.has_key?(meta, :closing) and {name, length(args)} in lwp
  end

  defp strip({name, _, _} = node, _lwp) when name in @skip, do: node

  defp strip({name, meta, args}, lwp) when is_atom(name) and is_list(args) do
    meta = if parens?(name, meta, args, lwp), do: Keyword.delete(meta, :closing), else: meta
    {name, meta, Enum.map(args, &strip_do_blocks(&1, lwp))}
  end

  defp strip(node, _lwp), do: node

  defp strip_do_blocks(keyword, lwp) when is_list(keyword) do
    Enum.map(keyword, fn
      {{:__block__, _, [block]} = key, body} when block in [:do, :else] ->
        {key, strip_body(body, lwp)}

      other ->
        other
    end)
  end

  defp strip_do_blocks(arg, _lwp), do: arg

  defp strip_body({:__block__, meta, exprs}, lwp) when is_list(exprs) do
    {:__block__, meta, Enum.map(exprs, &strip(&1, lwp))}
  end

  defp strip_body(expr, lwp), do: strip(expr, lwp)

  defp do_blocks(args) do
    Enum.flat_map(args, fn
      keyword when is_list(keyword) ->
        Enum.flat_map(keyword, fn
          {{:__block__, _, [block]}, body} when block in [:do, :else] -> statements(body)
          _ -> []
        end)

      _ ->
        []
    end)
  end
end
