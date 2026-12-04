defmodule PyroManiac.Aggregate do
  @moduledoc """
  Grouped numbers of a read: column summaries, group subtotals, charts,
  pivot tables and metrics. One `Ash.aggregate/3` call over the read
  action's query (its filter, preparations and policies) computes every
  value, with an aggregate per value or per cell.

  A measure is `%{name:, kind:, field:, rows:, columns:}`:

  - `kind`: `:count`, `:sum`, `:avg`, `:min` or `:max`; `field` (an
    attribute, a calculation or an aggregate of the resource that `expose`
    loads) for each kind but `:count`;
  - `rows` and `columns` (optional): the fields that group the value, an
    enum or boolean attribute, or a `belongs_to` relationship. The groups
    are an enum's values in order, `true` and `false`, or the related
    records (read with the actor, by their label, at most
    #{50}; the rest is one "Other" group). A field that may be nil has a
    group for nil (`""`).

  The rows may be the days, weeks or months of a date or a date-time
  attribute instead: `period` (`:day`, `:week`, `:month`) and `periods`
  (how many, #{12} without it, at most #{50}) group the records by the
  last periods up to the current one, in the UTC calendar (a week starts
  on Monday). Each group's key and label is the ISO date of its first
  day; the total of such a measure counts only the records in the periods.

  `filter` (optional) is a filter input of the measure alone, restricted
  as the call's (a facet count: the records of a search).

  A measure may name another read action of the resource, `read` (a read
  exposed with `aggregate? true`, such as the previous period of a
  metric): it is computed over that read's query, with the same filter and
  no arguments, in the same call.

  Each measure gives points `%{measure:, row:, row_label:, column:,
  column_label:, value:}`: one per cell, with `nil` as the row or the column
  of a total (a measure with rows has a point per row and the total; with
  rows and columns, also the totals of each row and each column). Values
  are floats, or nil when no record has one.

  A field has at most #{50} groups, and a call at most #{500} values;
  anything beyond is an error that points to a generic action of the app.
  A template's grouped numbers are checked against these caps when it
  compiles (`PyroManiac.Template.Ash.Grouped`); the error here is for a
  call that a page did not write.
  """
  @moduledoc group: "PyroManiac"

  require Ash.Expr

  @max_groups 50
  @max_values 500
  @kinds ~w(count sum avg min max)a
  @periods ~w(day week month)a
  @default_periods 12

  @doc "The kinds of measures."
  def kinds, do: @kinds

  @doc "The most groups of one field."
  def max_groups, do: @max_groups

  @doc "The most values of one call."
  def max_values, do: @max_values

  @doc "The periods that group a date: `:day`, `:week` and `:month`."
  def periods, do: @periods

  @doc "How many periods group a date when the measure does not say."
  def default_periods, do: @default_periods

  @doc """
  Runs the measures over the read `action` of `resource`. Options:
  `:actor`, `:tenant`, `:context`, `:input` (the action's arguments) and
  `:filter` (a filter input with the server's names, restricted to the
  fields that `expose` lets the browser filter on). Gives `{:ok, points}` or
  `{:error, message}`.
  """
  def run(resource, action, measures, opts \\ []) do
    with {:ok, specs} <- specs(resource, action, measures, opts),
         :ok <- within_cap(specs),
         {:ok, values} <- values(resource, action, specs, opts) do
      {:ok, points(specs, values)}
    end
  end

  # One `Ash.aggregate/3` call for each read of the measures.
  defp values(resource, action, specs, opts) do
    specs
    |> Enum.with_index()
    |> Enum.group_by(fn {spec, _i} -> spec.read end)
    |> Enum.reduce_while({:ok, %{}}, fn {read, indexed}, {:ok, acc} ->
      read_opts = if read == action, do: opts, else: Keyword.put(opts, :input, %{})

      aggregates =
        for {spec, i} <- indexed, {cell, j} <- Enum.with_index(spec.cells) do
          {:"pm_#{i}_#{j}", spec.kind, aggregate_opts(resource, spec, cell)}
        end

      with {:ok, query} <- query(resource, read, read_opts),
           {:ok, values} <- aggregate(query, aggregates, opts) do
        {:cont, {:ok, Map.merge(acc, values)}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp aggregate(_query, [], _opts), do: {:ok, %{}}
  defp aggregate(query, aggregates, opts), do: Ash.aggregate(query, aggregates, scope(opts))

  defp scope(opts), do: Keyword.take(opts, [:actor, :tenant, :context])

  @doc false
  def query(resource, action, opts) do
    case Ash.Resource.Info.action(resource, action) do
      %{type: :read} ->
        query = Ash.Query.for_read(resource, action, opts[:input] || %{}, scope(opts))

        case opts[:filter] &&
               PyroManiac.Surface.restrict_filter(resource, action, opts[:filter]) do
          nil -> {:ok, query}
          filter when filter == %{} -> {:ok, query}
          filter -> {:ok, Ash.Query.filter_input(query, filter)}
        end

      _ ->
        {:error, "#{inspect(action)} is not a read action of #{inspect(resource)}"}
    end
  end

  defp specs(resource, action, measures, opts) do
    Enum.reduce_while(measures, {:ok, []}, fn measure, {:ok, acc} ->
      case spec(resource, action, measure, opts) do
        {:ok, spec} -> {:cont, {:ok, acc ++ [spec]}}
        error -> {:halt, error}
      end
    end)
  end

  defp spec(resource, action, measure, opts) do
    kind = to_atom(measure[:kind], @kinds)

    with {:ok, kind} <- kind(kind, measure[:kind]),
         {:ok, action} <- read(resource, action, measure[:read]),
         {:ok, field} <- field(resource, action, kind, measure[:field]),
         {:ok, rows, window} <- rows(resource, measure, opts),
         {:ok, columns} <- groups(resource, measure[:columns], opts),
         {:ok, filter} <- measure_filter(resource, action, measure[:filter]) do
      {:ok,
       %{
         name: to_string(measure[:name] || "value"),
         read: action,
         kind: kind,
         field: field,
         filters: Enum.reject([window, filter], &is_nil/1),
         cells: cells(rows, columns)
       }}
    end
  end

  # The rows of a measure: the groups of a field, or the periods of a date
  # (with the filter of the whole window, for the total).
  defp rows(resource, measure, opts) do
    case measure[:period] do
      period when period in [nil, ""] ->
        with {:ok, rows} <- groups(resource, measure[:rows], opts), do: {:ok, rows, nil}

      period ->
        date_groups(resource, measure[:rows], period, measure[:periods])
    end
  end

  defp measure_filter(_resource, _action, filter) when filter in [nil, %{}], do: {:ok, nil}

  defp measure_filter(resource, action, filter) when is_map(filter) do
    case PyroManiac.Surface.restrict_filter(resource, action, filter) do
      nil -> {:ok, nil}
      restricted when restricted == %{} -> {:ok, nil}
      restricted -> {:ok, {:input, restricted}}
    end
  end

  defp measure_filter(_resource, _action, _filter), do: {:error, "a measure's filter is a map"}

  @doc false
  # Whether a field groups by periods: a date or a date-time attribute.
  def date_field(resource, name) do
    name = to_string(name)

    case Enum.find(
           Ash.Resource.Info.public_attributes(resource),
           &(Atom.to_string(&1.name) == name)
         ) do
      %{type: type} = attribute ->
        cond do
          type == Ash.Type.Date ->
            {:date, attribute}

          type in [Ash.Type.UtcDatetime, Ash.Type.UtcDatetimeUsec, Ash.Type.DateTime] ->
            {:datetime, attribute}

          type == Ash.Type.NaiveDatetime ->
            {:naive, attribute}

          true ->
            :error
        end

      nil ->
        :error
    end
  end

  defp date_groups(resource, field, period, count) do
    period = to_atom(period, @periods)
    count = count || @default_periods

    with :ok <- check_periods(period, count) do
      case date_field(resource, field) do
        :error ->
          {:error, "`#{field}` cannot group by #{period}: it is not a date or a date-time"}

        {kind, attribute} ->
          period_groups(attribute.name, kind, period, count)
      end
    end
  end

  defp check_periods(nil, _count),
    do: {:error, "a period is #{Enum.map_join(@periods, ", ", &Atom.to_string/1)}"}

  defp check_periods(_period, count)
       when is_integer(count) and count >= 1 and count <= @max_groups,
       do: :ok

  defp check_periods(_period, _count),
    do: {:error, "the periods of a date are 1 to #{@max_groups}"}

  # The groups of the last `count` periods of a date field, and the filter of
  # the whole window.
  defp period_groups(name, kind, period, count) do
    starts = period_starts(Date.utc_today(), period, count)
    ends = tl(starts) ++ [next_start(List.last(starts), period)]
    ref = Ash.Expr.ref(name)

    groups =
      for {from, to} <- Enum.zip(starts, ends) do
        {from_v, to_v} = {bound(from, kind), bound(to, kind)}
        text = Date.to_iso8601(from)
        %{key: text, label: text, filter: Ash.Expr.expr(^ref >= ^from_v and ^ref < ^to_v)}
      end

    {first, last} = {bound(hd(starts), kind), bound(List.last(ends), kind)}
    {:ok, groups, {:expr, Ash.Expr.expr(^ref >= ^first and ^ref < ^last)}}
  end

  @doc false
  # The first days of the last `count` periods up to the one of `today`, in order.
  def period_starts(today, period, count) do
    current = period_start(today, period)
    for i <- (count - 1)..0//-1, do: shift(current, period, -i)
  end

  defp period_start(date, :day), do: date
  defp period_start(date, :week), do: Date.beginning_of_week(date, :monday)
  defp period_start(date, :month), do: Date.beginning_of_month(date)

  defp shift(date, :day, n), do: Date.add(date, n)
  defp shift(date, :week, n), do: Date.add(date, 7 * n)
  defp shift(date, :month, n), do: Date.shift(date, month: n)

  defp next_start(date, period), do: shift(date, period, 1)

  defp bound(date, :date), do: date
  defp bound(date, :datetime), do: DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
  defp bound(date, :naive), do: NaiveDateTime.new!(date, ~T[00:00:00])

  defp cells(nil, nil), do: [{nil, nil}]
  defp cells(rows, nil), do: for(r <- rows, do: {r, nil}) ++ [{nil, nil}]
  defp cells(nil, columns), do: for(c <- columns, do: {nil, c}) ++ [{nil, nil}]
  defp cells(rows, columns), do: for(r <- rows ++ [nil], c <- columns ++ [nil], do: {r, c})

  # The read of a measure: the call's, or another read of the resource
  # exposed with `aggregate? true`.
  defp read(_resource, action, name) when name in [nil, ""], do: {:ok, action}

  defp read(resource, action, name) do
    found =
      Enum.find(Ash.Resource.Info.actions(resource), fn a ->
        a.type == :read and Atom.to_string(a.name) == to_string(name)
      end)

    cond do
      found && found.name == action ->
        {:ok, action}

      found && PyroManiac.Resource.Info.aggregate?(resource, found.name) ->
        {:ok, found.name}

      true ->
        {:error, "`#{name}` is not a read of #{inspect(resource)} exposed with `aggregate? true`"}
    end
  end

  defp kind(nil, given), do: {:error, "#{inspect(given)} is not a measure (#{kinds_text()})"}
  defp kind(kind, _given), do: {:ok, kind}

  defp kinds_text, do: Enum.map_join(@kinds, ", ", &Atom.to_string/1)

  defp to_atom(value, allowed) when is_atom(value), do: if(value in allowed, do: value)

  defp to_atom(value, allowed) when is_binary(value),
    do: Enum.find(allowed, &(Atom.to_string(&1) == value))

  defp to_atom(_value, _allowed), do: nil

  defp field(_resource, _action, :count, _field), do: {:ok, nil}

  defp field(_resource, _action, kind, field) when field in [nil, ""],
    do: {:error, "#{kind} needs a field"}

  defp field(resource, action, kind, field) when is_binary(field) or is_atom(field) do
    case loaded_field(resource, action, field) do
      {:ok, name} -> {:ok, name}
      {:error, message} -> {:error, "#{kind}: #{message}"}
    end
  end

  defp field(_resource, _action, kind, _field), do: {:error, "#{kind} needs a field"}

  defp loaded_field(resource, action, field) do
    loads =
      case PyroManiac.Resource.Info.exposed(resource, action) do
        %{loads: loads} -> loads
        nil -> []
      end

    name = Enum.find(loads, &(is_atom(&1) and Atom.to_string(&1) == to_string(field)))

    cond do
      name == nil -> {:error, "`#{field}` is not a field that `expose #{inspect(action)}` loads"}
      Ash.Resource.Info.field(resource, name) -> {:ok, name}
      true -> {:error, "`#{field}` is not a field of #{inspect(resource)}"}
    end
  end

  # The groups of a field: `[%{key:, label:, filter:}]`, or nil without one.
  defp groups(_resource, nil, _opts), do: {:ok, nil}
  defp groups(_resource, "", _opts), do: {:ok, nil}

  defp groups(resource, name, opts) do
    case group_field(resource, name) do
      {:attribute, attribute} -> {:ok, attribute_groups(attribute)}
      {:belongs_to, rel} -> related_groups(rel, opts)
      :error -> {:error, "`#{name}` cannot group: it is not an enum, a boolean or a belongs_to"}
    end
  end

  @doc false
  # How a field groups: an enum or boolean attribute, or a belongs_to.
  def group_field(resource, name) do
    name = to_string(name)

    attribute =
      Enum.find(Ash.Resource.Info.public_attributes(resource), &(Atom.to_string(&1.name) == name))

    relationship =
      Enum.find(
        Ash.Resource.Info.public_relationships(resource),
        &(Atom.to_string(&1.name) == name)
      )

    cond do
      attribute && (enum?(attribute) or attribute.type == Ash.Type.Boolean) ->
        {:attribute, attribute}

      relationship && relationship.type == :belongs_to ->
        {:belongs_to, relationship}

      true ->
        :error
    end
  end

  defp enum?(%{type: Ash.Type.Atom, constraints: constraints}),
    do: is_list(constraints[:one_of])

  defp enum?(%{type: type}),
    do:
      is_atom(type) and Code.ensure_loaded?(type) and function_exported?(type, :values, 0) and
        Spark.implements_behaviour?(type, Ash.Type.Enum)

  @doc false
  # The values of an enum attribute (an `Ash.Type.Enum`, or an atom with `one_of`).
  def enum_values(%{type: Ash.Type.Atom, constraints: constraints}), do: constraints[:one_of]
  def enum_values(%{type: type}), do: type.values()

  defp attribute_groups(%{type: Ash.Type.Boolean} = attribute) do
    for(value <- [true, false], do: group(attribute.name, value, to_string(value), label(value))) ++
      nil_group(attribute.name, attribute.allow_nil?)
  end

  defp attribute_groups(attribute) do
    for(
      value <- enum_values(attribute),
      do: group(attribute.name, value, to_string(value), enum_label(attribute.type, value))
    ) ++ nil_group(attribute.name, attribute.allow_nil?)
  end

  defp group(field, value, key, label) do
    %{key: key, label: label, filter: Ash.Expr.expr(^Ash.Expr.ref(field) == ^value)}
  end

  defp nil_group(_field, false), do: []

  defp nil_group(field, true),
    do: [
      %{
        key: "",
        label: PyroManiac.Gettext.t("None"),
        filter: Ash.Expr.expr(is_nil(^Ash.Expr.ref(field)))
      }
    ]

  defp label(true), do: PyroManiac.Gettext.t("Yes")
  defp label(false), do: PyroManiac.Gettext.t("No")

  @doc false
  # The label of an enum value: the type's `label/1`, else the humanized value.
  def enum_label(type, value) do
    if function_exported?(type, :label, 1) do
      to_string(type.label(value))
    else
      value |> to_string() |> String.replace("_", " ") |> String.capitalize()
    end
  end

  defp related_group(record, rel, label) do
    id = Map.get(record, rel.destination_attribute)
    text = if label, do: Map.get(record, label), else: id

    %{
      key: to_string(id),
      label: to_string(text),
      filter: Ash.Expr.expr(^Ash.Expr.ref(rel.source_attribute) == ^id)
    }
  end

  defp related_groups(rel, opts) do
    destination = rel.destination
    label = PyroManiac.Resource.Info.default_label(destination)
    sort = if label, do: [{label, :asc}], else: []

    query =
      destination
      |> Ash.Query.for_read(primary_read(destination), %{}, scope(opts))
      |> Ash.Query.sort(sort)
      |> Ash.Query.limit(@max_groups + 1)

    case Ash.read(query, scope(opts)) do
      {:ok, records} ->
        {shown, rest} = Enum.split(records, @max_groups)
        source = rel.source_attribute
        attribute = Ash.Resource.Info.attribute(rel.source, source)
        ids = Enum.map(shown, &Map.get(&1, rel.destination_attribute))

        groups = Enum.map(shown, &related_group(&1, rel, label))

        other =
          if rest == [],
            do: [],
            else: [
              %{
                key: "other",
                label: PyroManiac.Gettext.t("Other"),
                filter: Ash.Expr.expr(^Ash.Expr.ref(source) not in ^ids)
              }
            ]

        {:ok,
         groups ++
           other ++ nil_group(source, (attribute && attribute.allow_nil?) || rel.allow_nil?)}

      {:error, error} ->
        {:error, error}
    end
  end

  defp primary_read(resource) do
    case Ash.Resource.Info.primary_action(resource, :read) do
      %{name: name} -> name
      nil -> :read
    end
  end

  defp within_cap(specs) do
    total = specs |> Enum.map(&length(&1.cells)) |> Enum.sum()

    cond do
      Enum.any?(specs, &too_many_groups?/1) ->
        {:error,
         "a field has more than #{@max_groups} groups; compute these numbers in a generic action of the app"}

      total > @max_values ->
        {:error,
         "#{total} values are more than #{@max_values}; compute these numbers in a generic action of the app"}

      true ->
        :ok
    end
  end

  # An "Other" and a nil group come on top of the most groups.
  defp too_many_groups?(%{cells: cells}) do
    rows = cells |> Enum.map(&elem(&1, 0)) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    columns = cells |> Enum.map(&elem(&1, 1)) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    length(rows) > @max_groups + 2 or length(columns) > @max_groups + 2
  end

  defp aggregate_opts(resource, spec, {row, column}) do
    exprs = for(%{filter: f} <- [row, column], do: f) ++ for({:expr, f} <- spec.filters, do: f)
    inputs = for {:input, f} <- spec.filters, do: f

    opts = if spec.field, do: [field: spec.field], else: []

    case {exprs, inputs} do
      {[], []} -> opts
      _ -> Keyword.put(opts, :query, cell_query(resource, exprs, inputs))
    end
  end

  defp cell_query(resource, exprs, inputs) do
    query = Enum.reduce(inputs, Ash.Query.new(resource), &Ash.Query.filter_input(&2, &1))

    case exprs do
      [] -> query
      exprs -> Ash.Query.do_filter(query, Enum.reduce(exprs, &Ash.Expr.expr(^&2 and ^&1)))
    end
  end

  defp points(specs, values) do
    for {spec, i} <- Enum.with_index(specs), {{row, column}, j} <- Enum.with_index(spec.cells) do
      %{
        measure: spec.name,
        row: row && row.key,
        row_label: row && row.label,
        column: column && column.key,
        column_label: column && column.label,
        value: number(Map.get(values, :"pm_#{i}_#{j}"))
      }
    end
  end

  @doc false
  def number(nil), do: nil
  def number(%Decimal{} = d), do: Decimal.to_float(d)
  def number(n) when is_integer(n), do: n * 1.0
  def number(n) when is_float(n), do: n
  # A unit of ash_localize (`%Localize.Unit{}`): its number in the base unit.
  def number(%{__struct__: Localize.Unit} = unit), do: number(PyroManiac.Localize.plain(unit))
  def number(_other), do: nil
end
