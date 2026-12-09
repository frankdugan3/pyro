defmodule Pyro.Expr.Functions do
  @moduledoc """
  The built-in functions of Expr, each a `Pyro.Expr.Function`, and the
  functions in scope of a component.

  Dates are ISO date strings (`"2026-11-12"`):

    * `date_add(day, days)`, `date_add_months(day, months)` (the same day
      of the month, or the last of a shorter month), `date_diff(to, from)`
      (days), `weekday(day)` (1 for Monday to 7 for Sunday),
      `week_start(day, starts_on)`, `month_start(day)`, `month_end(day)`,
      `date_range(first, last)`, `date_min(days)` and `date_max(days)`;
    * the calendar grids: `month_weeks(date, starts_on, items)`, the weeks
      of a month with the items' bars in lanes, and `time_columns(days,
      items)`, the timed items of days in columns.

  Lists: `list_swap(list, i, j)`, `list_insert(list, i, item)`,
  `list_at(list, i)`, `list_last(list)`, `list_index(strings, item)`,
  `list_before(strings, item)`, `list_after(strings, item)`,
  `join(strings, separator)`, `pack_lanes(items)` (each item in the
  first lane that it does not overlap) and `list_order(items, ids)` (the
  items with an `id` in the order of `ids`).

  Numbers: `per_mille(part, whole)`, `sum(integers)` and
  `nice_ticks(low, high, count)` (the round ticks of a chart's axis).

  Strings: `downcase/1`, `upcase/1`, `starts_with?/2`, `ends_with?/2`,
  `contains?/2`, `after_last(text, separator)`, `grapheme_count/1`,
  `initials/1` and `hash_hue/1`.

  Each one's docs and examples are in its module (`list/0`).
  """

  alias Pyro.Expr.Function
  alias Pyro.Template.Lower

  @builtins [
    Pyro.Expr.Functions.DateAdd,
    Pyro.Expr.Functions.DateAddMonths,
    Pyro.Expr.Functions.DateDiff,
    Pyro.Expr.Functions.Weekday,
    Pyro.Expr.Functions.WeekStart,
    Pyro.Expr.Functions.MonthStart,
    Pyro.Expr.Functions.MonthEnd,
    Pyro.Expr.Functions.DateRange,
    Pyro.Expr.Functions.DateMin,
    Pyro.Expr.Functions.DateMax,
    Pyro.Expr.Functions.MonthWeeks,
    Pyro.Expr.Functions.TimeColumns,
    Pyro.Expr.Functions.ListSwap,
    Pyro.Expr.Functions.ListInsert,
    Pyro.Expr.Functions.ListAt,
    Pyro.Expr.Functions.ListLast,
    Pyro.Expr.Functions.ListIndex,
    Pyro.Expr.Functions.ListBefore,
    Pyro.Expr.Functions.ListAfter,
    Pyro.Expr.Functions.Join,
    Pyro.Expr.Functions.PackLanes,
    Pyro.Expr.Functions.ListOrder,
    Pyro.Expr.Functions.Downcase,
    Pyro.Expr.Functions.Upcase,
    Pyro.Expr.Functions.StartsWith,
    Pyro.Expr.Functions.EndsWith,
    Pyro.Expr.Functions.Contains,
    Pyro.Expr.Functions.ReplaceAll,
    Pyro.Expr.Functions.AfterLast,
    Pyro.Expr.Functions.GraphemeCount,
    Pyro.Expr.Functions.Initials,
    Pyro.Expr.Functions.HashHue,
    Pyro.Expr.Functions.PerMille,
    Pyro.Expr.Functions.Sum,
    Pyro.Expr.Functions.NiceTicks
  ]

  @doc "The modules of the built-in functions."
  def list, do: @builtins

  @doc "The built-in functions, `%{name => %Pyro.Expr.Function{}}`."
  def builtins, do: Map.new(@builtins, &{&1.__pyro_function__().name, Function.spec(&1)})

  @doc """
  The function modules of a `functions:` option, in order and once each.
  The option is a list of modules, or one module: each is a function
  (`use Pyro.Expr.Function`), or a module whose `functions/0` lists the
  functions of a library or an app, so that the list is written once:

      defmodule Brewery.Expr do
        def functions, do: [Brewery.Expr.Plato, Brewery.Expr.Abv]
      end

      use Pyro.Component, functions: Brewery.Expr

  Any other module stays in the list, and `scope/1` names it.
  """
  def modules(nil), do: []
  def modules(module) when is_atom(module), do: modules([module])

  def modules(modules) when is_list(modules) do
    {list, _} = expand(modules, MapSet.new())
    list |> Enum.reverse() |> Enum.uniq()
  end

  defp expand(modules, seen) do
    Enum.reduce(modules, {[], seen}, fn module, {acc, seen} ->
      cond do
        MapSet.member?(seen, module) ->
          {acc, seen}

        Code.ensure_compiled(module) == {:module, module} and not Function.function?(module) and
            function_exported?(module, :functions, 0) ->
          {inner, seen} = expand(List.wrap(module.functions()), MapSet.put(seen, module))
          {inner ++ acc, seen}

        true ->
          {[module | acc], MapSet.put(seen, module)}
      end
    end)
  end

  @doc """
  The functions in scope: the built-ins and the function modules of
  `sources`, `[{source, modules}]` (a library, an app, an extension or
  the component, for the messages), as `{:ok, %{name => spec}}`, or
  `{:error, why}` when a module is not a function, or two functions have
  one name (or one TypeScript name, `foo?` and `foo`).
  """
  def scope(sources) do
    builtins = builtins()

    Enum.reduce_while(sources, {:ok, builtins}, fn {source, modules}, {:ok, acc} ->
      case add_all(modules, source, acc, builtins) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        error -> {:halt, error}
      end
    end)
  end

  defp add_all(modules, source, acc, builtins) do
    Enum.reduce_while(Enum.uniq(modules), {:ok, acc}, fn module, {:ok, acc} ->
      case add(module, source, acc, builtins) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        error -> {:halt, error}
      end
    end)
  end

  defp add(module, source, acc, builtins) do
    with true <- Code.ensure_compiled(module) == {:module, module} or {:not_function, module},
         true <- Function.function?(module) or {:not_function, module} do
      spec = Function.spec(module)

      case clash(spec, source, acc, builtins) do
        nil -> {:ok, Map.put(acc, spec.name, spec)}
        why -> {:error, why}
      end
    else
      {:not_function, module} ->
        {:error,
         "#{inspect(source)} lists #{inspect(module)}, which is not a function (`use Pyro.Expr.Function`)."}
    end
  end

  defp clash(%Function{module: module} = spec, source, acc, builtins) do
    ts = Function.ts_name(spec)
    same_ts = Enum.find(Map.values(acc), &(Function.ts_name(&1) == ts and &1.module != module))

    cond do
      Map.has_key?(builtins, spec.name) and builtins[spec.name].module != module ->
        "#{inspect(module)} (of #{inspect(source)}) is named `#{spec.name}`, which is a built-in function of Expr (#{inspect(builtins[spec.name].module)})."

      Map.has_key?(acc, spec.name) and acc[spec.name].module != module ->
        "#{inspect(module)} (of #{inspect(source)}) and #{inspect(acc[spec.name].module)} are both named `#{spec.name}`."

      same_ts != nil ->
        "#{inspect(module)} (`#{spec.name}`, of #{inspect(source)}) and #{inspect(same_ts.module)} (`#{same_ts.name}`) have one TypeScript name, `#{ts}`."

      true ->
        nil
    end
  end

  @doc """
  The functions that a library's packages carry, `[%Pyro.Expr.Function{}]`
  by name: the built-ins, the library's own (`functions:`) and any other
  that its components call. An app's templates (pyro_maniac's pages) call
  them from the library's package.
  """
  def of_library(%Pyro.IR.Library{} = lib) do
    (list() ++ lib.functions)
    |> Enum.map(&Function.spec/1)
    |> Kernel.++(used(lib.components))
    |> Enum.uniq_by(& &1.name)
    |> Enum.sort_by(& &1.name)
  end

  @doc """
  The functions that typed trees call (a component, its helpers, a
  template), `[%Pyro.Expr.Function{}]` by name.
  """
  def used(term) do
    term
    |> Lower.find_all(:fun)
    |> Enum.flat_map(fn
      {:fun, _, {name, module}, args} when is_atom(name) and is_list(args) -> [module]
      _ -> []
    end)
    |> Enum.uniq()
    |> Enum.map(&Function.spec/1)
    |> Enum.sort_by(& &1.name)
  end
end
