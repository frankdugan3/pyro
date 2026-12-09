defmodule PyroManiac.Template.Ash.Grouped do
  @moduledoc """
  Grouped numbers, export and import in `~PYRO` (`PyroManiac.Template.Ash`),
  through the generic actions of `PyroManiac.Aggregate`,
  `PyroManiac.Export` and `PyroManiac.Import`:

    * `:pm-aggregate`: `:pm-aggregate="n <- count of Batch.late"`,
      `:pm-aggregate="v <- sum volume_l of Batch.this_month where {f}"`; `n`
      is a number in the whole template (`{n}`, `:if={n > 0}`; 0 until the
      call answers), and on a component that declares `measure` (a Metric)
      the value fills the measure's prop. `:pm-compare-to={Batch.last_month}`
      beside it measures another read of the resource in the same call (the
      aggregate's `where` applies to it too) and fills the component's
      `previous` (a Metric's trend).
    * A `:pm-read` on a component that declares `measure` reads no records:
      the component shows a measure of them. A series (`measure :data`, a
      BarChart) takes `by={:stage}` and `measure={sum(:volume_l)}`
      (`count()`, `sum`, `avg`, `min`, `max`); a pivot (`measure :cells`, a
      PivotTable, a LineChart) takes `rows={:brewer}`, `columns={:stage}`
      and `measure`; `by` and `series` are the same as `rows` and
      `columns`. A field that groups is an enum or a boolean attribute or a
      `belongs_to`; the rows may also be the last days, weeks or months of
      a date (`by={week(:brew_date)}`, `by={month(:shipped_on, 6)}`: 12
      periods without a number), which fill the component's `period`. A
      pivot-shaped chart without `series` takes a list of measures, one
      series each (`measure={[min(:value), max(:value)]}`). A chart leaves
      out the groups and the series without a value (0 or none), except the
      periods of a date; `empty="show"` keeps them.
    * `:pm-to="BatchesPage with f"` on such a chart links each bar, slice or
      cell to the target with its FilterBar `f` set to the point's groups
      (`/batches?f[stage]=brewing`).
    * On a DataTable with a `:pm-read`: `summary={:sum}` on a `:pm-column` column
      fills the column's footer with the measure over every matching
      record; `:pm-group={:stage}` sorts the rows by the field first and gives
      each group a head with its count and the summaries of the group,
      across pages, and a toggle.
    * `:pm-run={export(batches, :csv)}` (or `:xlsx`) downloads every record of
      the read `batches` (its filter and sort), with the `:pm-column` columns
      of the components that show it.
    * `:pm-run={import(create, ingredients)}` opens a dialog that imports a
      CSV file with the create action, exposed with `import? true`: it maps
      the columns by name, previews each row's errors, then creates the
      rows; `ingredients` names the read of the resource.
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, SlotEntry, Types}
  alias PyroManiac.Template.Ash.{Actions, Check, Query, Schema, To}
  alias PyroManiac.Template.Ash.Boards.Group

  defstruct [
    :kind,
    :name,
    :resource,
    :action,
    :rpc,
    :query,
    :read,
    :group,
    :link,
    :period,
    keep_empty: false,
    measures: [],
    summaries: %{},
    count: nil,
    props: %{}
  ]

  defmodule Transfer do
    @moduledoc "A resolved `export(read, format)` or `import(action, read)` of `:pm-run`."
    defstruct [
      :kind,
      :resource,
      :action,
      :rpc,
      :read,
      :format,
      :event,
      :title,
      upsert?: false,
      inputs: []
    ]
  end

  @kinds [:count, :sum, :avg, :min, :max]
  @numeric [:number]

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  defp short(module), do: inspect(module) |> String.split(".") |> List.last()

  defp ir(node, env), do: env[:component] && env.component.(node.module)

  @doc "Whether a component declares `measure` (a chart, a pivot table, a metric)."
  def measure?(%Component{} = node, env) do
    case ir(node, env) do
      %{measures: [_ | _]} -> true
      _ -> false
    end
  end

  def measure?(_node, _env), do: false

  # `:pm-aggregate` --------------------------------------------------------------------

  @doc "Checks `:pm-aggregate`: a number of the template, and the `measure` of a component."
  def check_aggregate(%Directive{value: %__MODULE__{}}, node, _env), do: {:ok, node}

  def check_aggregate(%Directive{value: %Query{measure: {kind, field, at}} = q} = d, node, env) do
    with {:ok, prop} <- measure_prop(d, node, env),
         {:ok, q} <- Check.query(q, env),
         {:ok, measure} <- measure(q.resolved.resource, q.resolved.action, kind, field, at),
         {:ok, previous} <- previous(d, node, env, q, {kind, field, at}),
         {:ok, rpc} <- aggregate_rpc(d, q) do
      measures = [Map.put(measure, :name, "value") | previous]

      props =
        %{value: prop && Atom.to_string(prop)}
        |> then(&if(previous != [], do: Map.put(&1, :previous, "previous"), else: &1))

      grouped = %__MODULE__{
        kind: :metric,
        name: q.name,
        resource: q.resolved.resource,
        action: q.resolved.action,
        rpc: rpc,
        query: q,
        measures: measures,
        props: props
      }

      with :ok <- within_caps(d, grouped) do
        {:ok, Extension.put(node, %{d | value: grouped})}
      end
    end
  end

  def check_aggregate(d, _node, _env),
    do: {:error, [err(d, "`:pm-aggregate` is `n <- count of Batch.read`.")]}

  @doc "Checks `:pm-compare-to`: it belongs beside an `:pm-aggregate`, which measures it."
  def check_previous(d, node, _env) do
    if Enum.any?(node.ext, &(&1.name == :aggregate)),
      do: {:ok, node},
      else:
        {:error,
         [
           err(
             d,
             "`:pm-compare-to` names the previous period of an `:pm-aggregate` beside it: `<Metric :pm-aggregate=\"n <- count of Batch.this_month\" :pm-compare-to={Batch.last_month} />`."
           )
         ]}
  end

  # The measure of the `:pm-compare-to` beside an aggregate: the same measure of
  # another read of the resource, which fills the component's `previous`.
  defp previous(_d, node, env, q, {kind, field, at}) do
    case Enum.find(node.ext, &(&1.name == :"compare-to")) do
      nil ->
        {:ok, []}

      %Directive{} = pd ->
        with {:ok, p} <- PyroManiac.Directives.CompareTo.query(pd),
             :ok <- previous_prop(pd, node, env),
             {:ok, p} <- Check.query(p, env),
             :ok <- same_resource(pd, q, p),
             :ok <- aggregate_open(pd, p.resolved.resource, p.resolved.action),
             {:ok, measure} <- measure(p.resolved.resource, p.resolved.action, kind, field, at) do
          {:ok, [Map.merge(measure, %{name: "previous", read: p.resolved.action})]}
        end
    end
  end

  defp previous_prop(d, node, env) do
    case ir(node, env) do
      %{props: props} ->
        if Enum.any?(props, &(&1.name == :previous)),
          do: :ok,
          else:
            {:error,
             [
               err(
                 d,
                 "#{short(node.module)} has no `previous` prop, which `:pm-compare-to` fills."
               )
             ]}

      _ ->
        {:error, [err(d, "`:pm-compare-to` fills a component's `previous` prop (a Metric's).")]}
    end
  end

  defp same_resource(d, q, p) do
    if p.resolved.resource == q.resolved.resource,
      do: :ok,
      else:
        {:error,
         [
           err(
             d,
             "`:pm-compare-to` reads #{Schema.short(p.resolved.resource)}; the aggregate reads #{Schema.short(q.resolved.resource)}. Name a read of #{Schema.short(q.resolved.resource)}."
           )
         ]}
  end

  # The component's measure prop; nil on an element, or a component without
  # one (the aggregate is only a number of the template).
  defp measure_prop(d, %Component{} = node, env) do
    case ir(node, env) do
      %{measures: [%{name: name} | _], props: props} ->
        prop = Enum.find(props, &(&1.name == name))

        if prop && list_type?(prop.type) do
          {:error,
           [
             err(
               d,
               "#{short(node.module)} shows a measure by groups: give it a `:pm-read` with `by={...}` and `measure={...}`, not `:pm-aggregate`."
             )
           ]}
        else
          {:ok, name}
        end

      _ ->
        {:ok, nil}
    end
  end

  defp measure_prop(_d, _node, _env), do: {:ok, nil}

  defp list_type?({:list, _}), do: true
  defp list_type?(_), do: false

  # A read open to grouped numbers: exposed with `aggregate? true`.
  defp aggregate_open(d, resource, action) do
    if PyroManiac.Resource.Info.aggregate?(resource, action),
      do: :ok,
      else:
        {:error,
         [
           err(
             d,
             "`#{action}` of #{Schema.short(resource)} is not open to grouped numbers. Add `aggregate? true` to its `expose` (`expose #{inspect(action)}, aggregate?: true`)."
           )
         ]}
  end

  defp aggregate_rpc(d, q) do
    {aggregate, _export} = PyroManiac.Resource.Info.read_rpc_actions(q.resolved.action)

    with :ok <- aggregate_open(d, q.resolved.resource, q.resolved.action) do
      aggregate_function(d, q, aggregate)
    end
  end

  defp aggregate_function(d, q, aggregate) do
    case Schema.rpc_function(q.resolved.resource, aggregate) do
      nil ->
        {:error,
         [
           err(
             d,
             "#{Schema.short(q.resolved.resource)} has no aggregate RPC action for `#{q.resolved.action}`. Use `AshTypescript.Resource` on it and `PyroManiac.Domain.Typescript` (`mode :auto`) on its domain."
           )
         ]}

      rpc ->
        {:ok, rpc}
    end
  end

  # A measure of a field of the resource: `%{kind:, field:}` (server names).
  defp measure(resource, action, kind, field, at) do
    cond do
      kind not in @kinds ->
        {:error,
         [err(at, "`#{kind}` is not a measure: #{Enum.map_join(@kinds, ", ", &"`#{&1}`")}.")]}

      kind == :count ->
        {:ok, %{kind: :count, field: nil}}

      field == nil ->
        {:error, [err(at, "`#{kind}` measures a field: `#{kind}(:volume_l)`.")]}

      true ->
        loads = (Schema.exposed(resource, action) || %{loads: []}).loads

        with {:ok, %{kind: fk}} <- field_info(resource, field, at),
             :ok <- loaded(resource, action, loads, field, at),
             :ok <- numeric(kind, fk, field, at) do
          {:ok, %{kind: kind, field: field}}
        end
    end
  end

  defp field_info(resource, field, at) do
    case Schema.field(resource, [field]) do
      {:ok, info} -> {:ok, info}
      {:error, message} -> {:error, [err(at, message)]}
    end
  end

  defp loaded(resource, action, loads, field, at) do
    if Schema.in_list?(loads, [field]),
      do: :ok,
      else:
        {:error,
         [
           err(
             at,
             "`#{field}` of #{Schema.short(resource)} is not loaded by `expose #{inspect(action)}`; add it to `loads`."
           )
         ]}
  end

  defp numeric(kind, fk, field, at) when kind in [:sum, :avg] do
    if fk in @numeric,
      do: :ok,
      else: {:error, [err(at, "`#{kind}` takes a number; `#{field}` is #{Schema.show(fk)}.")]}
  end

  defp numeric(_kind, _fk, _field, _at), do: :ok

  # The caps of `PyroManiac.Aggregate` ---------------------------------------------------

  @escape "compute these numbers in a generic action of the app instead, bound with `:pm-call` (`:pm-call=\"n <- Batch.stats\"`)"

  # A field groups into at most `max_groups` groups and a call computes at
  # most `max_values` values (`PyroManiac.Aggregate`). An enum is its values
  # (and nil); a boolean `true` and `false` (and nil); a `belongs_to` at
  # most `max_groups` records, "Other" and nil.
  defp within_caps(d, %__MODULE__{resource: resource, measures: measures}) do
    max_groups = PyroManiac.Aggregate.max_groups()
    max_values = PyroManiac.Aggregate.max_values()

    with {:ok, sizes} <- measure_sizes(d, resource, measures, max_groups) do
      total = Enum.sum(sizes)

      if total > max_values,
        do:
          {:error,
           [
             err(
               d,
               "These grouped numbers take up to #{total} values in one call, more than the #{max_values} of `PyroManiac.Aggregate` (a `belongs_to` counts as #{max_groups + 2} groups): group by fields with fewer values, or #{@escape}."
             )
           ]},
        else: :ok
    end
  end

  defp measure_sizes(d, resource, measures, max_groups) do
    Enum.reduce_while(measures, {:ok, []}, fn m, {:ok, acc} ->
      with {:ok, rows} <- row_size(d, resource, m, max_groups),
           {:ok, columns} <- group_size(d, resource, m[:columns], max_groups) do
        {:cont, {:ok, [cells(rows, columns) | acc]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp row_size(_d, _resource, %{period: period} = m, _max) when period != nil,
    do: {:ok, m[:periods]}

  defp row_size(d, resource, m, max), do: group_size(d, resource, m[:rows], max)

  defp cells(nil, nil), do: 1
  defp cells(rows, nil), do: rows + 1
  defp cells(nil, columns), do: columns + 1
  defp cells(rows, columns), do: (rows + 1) * (columns + 1)

  defp group_size(_d, _resource, nil, _max), do: {:ok, nil}

  defp group_size(d, resource, field, max) do
    case PyroManiac.Aggregate.group_field(resource, field) do
      {:belongs_to, _rel} ->
        {:ok, max + 2}

      {:attribute, %{type: Ash.Type.Boolean} = a} ->
        {:ok, 2 + nil_group(a)}

      {:attribute, a} ->
        values = length(PyroManiac.Aggregate.enum_values(a))

        if values > max,
          do:
            {:error,
             [
               err(
                 d,
                 "`#{field}` of #{Schema.short(resource)} has #{values} values, more than the #{max} groups of a field in `PyroManiac.Aggregate`: group by another field, or #{@escape}."
               )
             ]},
          else: {:ok, values + nil_group(a)}

      :error ->
        {:ok, nil}
    end
  end

  defp nil_group(%{allow_nil?: true}), do: 1
  defp nil_group(_attribute), do: 0

  # Charts and pivot tables ------------------------------------------------------------

  @doc """
  Checks a `:pm-read` on a component with `measure`: the read becomes the
  measure's aggregate (`by`, `rows`, `columns` and `measure` are its
  attributes, not the component's).
  """
  def check_chart(d, %Query{} = q, %Component{} = node, env) do
    ir = ir(node, env)
    [%{name: prop} | _] = ir.measures
    pivot? = Enum.any?(ir.props, &(&1.name == :column_headers))
    attrs = Map.new(node.attrs, &{&1.name, &1})
    rows_attr = if(pivot? and attrs["rows"], do: "rows", else: "by")
    columns_attr = if(attrs["columns"], do: "columns", else: "series")

    with {:ok, rows, period} <- rows_attr(d, attrs, rows_attr, q),
         {:ok, columns} <- columns_attr(d, attrs, columns_attr, q, pivot?),
         {:ok, measures} <- chart_measures(d, attrs["measure"], q, pivot? and columns == nil),
         {:ok, link} <- chart_link(node, env, q, rows, period, columns),
         {:ok, rpc} <- aggregate_rpc(d, q) do
      named = name_measures(measures, group_of(rows, columns, period))

      grouped = %__MODULE__{
        kind: chart_kind(pivot?, columns, measures),
        resource: q.resolved.resource,
        action: q.resolved.action,
        rpc: rpc,
        query: q,
        measures: named,
        link: link,
        period: period && elem(period, 0),
        keep_empty: match?(%Attr{value: {:string, "show"}}, attrs["empty"]),
        props: %{value: Atom.to_string(prop)}
      }

      with :ok <- within_caps(d, grouped), do: replace_read(d, node, grouped)
    end
  end

  defp columns_attr(d, attrs, name, q, true) when is_map_key(attrs, name),
    do: group_attr(d, attrs, name, q)

  defp columns_attr(_d, _attrs, _name, _q, _pivot?), do: {:ok, nil}

  defp group_of(rows, columns, nil), do: %{rows: rows, columns: columns, period: nil}

  defp group_of(rows, columns, {period, count}),
    do: %{rows: rows, columns: columns, period: period, periods: count}

  # One measure is `value`; several are `value_0`, `value_1`, ...
  defp name_measures([one], group), do: [Map.merge(one, Map.put(group, :name, "value"))]

  defp name_measures(many, group) do
    for {m, i} <- Enum.with_index(many), do: Map.merge(m, Map.put(group, :name, "value_#{i}"))
  end

  # A chart of groups and series without `series` (a LineChart of one
  # measure by week) has a series for each measure, as with several.
  defp chart_kind(false, _columns, _measures), do: :series
  defp chart_kind(true, nil, _measures), do: :measures
  defp chart_kind(true, _columns, [_one]), do: :pivot
  defp chart_kind(true, _columns, _many), do: :measures

  defp replace_read(d, node, grouped) do
    consumed = ["measure", "by", "rows", "columns", "series", "empty"]

    ext =
      Enum.flat_map(node.ext, fn
        %Directive{name: :read, line: l, column: c} = r when l == d.line and c == d.column ->
          [%{r | name: :grouped, value: grouped}]

        # A chart's `:pm-to` is in its aggregate (`link`); it lowers to nothing.
        %Directive{name: :to} = to ->
          [%{to | value: :chart}]

        other ->
          [other]
      end)

    {:ok, %{node | attrs: Enum.reject(node.attrs, &(&1.name in consumed)), ext: ext}}
  end

  # The rows of a chart: a field that groups, or the periods of a date
  # (`week(:brew_date)`, `month(:shipped_on, 6)`).
  defp rows_attr(d, attrs, name, q) do
    case attrs[name] do
      %Attr{value: %Expr{quoted: {period, _, [field | count]}} = e}
      when is_atom(period) and is_atom(field) and length(count) <= 1 ->
        if period in PyroManiac.Aggregate.periods(),
          do: period_rows(e, q.resolved.resource, period, field, count),
          else: {:error, [err(e, period_help(name))]}

      _ ->
        with {:ok, field} <- group_attr(d, attrs, name, q), do: {:ok, field, nil}
    end
  end

  defp period_help(name),
    do:
      "`#{name}` groups by a field (`#{name}={:stage}`) or by the days, weeks or months of a date: `#{name}={week(:brew_date)}`, `#{name}={month(:brew_date, 6)}`."

  defp period_rows(e, resource, period, field, count) do
    count = List.first(count, PyroManiac.Aggregate.default_periods())
    max = PyroManiac.Aggregate.max_groups()

    cond do
      not is_integer(count) or count < 1 or count > max ->
        {:error,
         [
           err(
             e,
             "`#{period}(:#{field}, n)` takes 1 to #{max} periods; #{inspect(count)} is not."
           )
         ]}

      PyroManiac.Aggregate.date_field(resource, field) == :error ->
        {:error,
         [
           err(
             e,
             "`#{field}` of #{Schema.short(resource)} is not a date or a date-time, so it has no #{period}s."
           )
         ]}

      true ->
        {:ok, field, {period, count}}
    end
  end

  defp chart_measures(d, %Attr{value: %Expr{quoted: list} = e}, q, true) when is_list(list) do
    if list == [] do
      {:error,
       [err(e, "`measure` lists at least one measure: `measure={[min(:value), max(:value)]}`.")]}
    else
      Enum.reduce_while(list, {:ok, []}, &add_measure(d, e, q, &1, &2))
    end
  end

  defp chart_measures(_d, %Attr{value: %Expr{quoted: list} = e}, _q, false) when is_list(list),
    do:
      {:error,
       [
         err(
           e,
           "A list of measures is for a chart of series (a LineChart) without `series`: each measure is a series."
         )
       ]}

  defp chart_measures(d, attr, q, _many?) do
    with {:ok, m} <- chart_measure(d, attr, q), do: {:ok, [m]}
  end

  defp add_measure(d, e, q, quoted, {:ok, acc}) do
    case chart_measure(d, %Attr{value: %{e | quoted: quoted}}, q) do
      {:ok, m} -> {:cont, {:ok, acc ++ [m]}}
      error -> {:halt, error}
    end
  end

  @doc "The label of a measure's series, a message of the domain `pyro_maniac`."
  def measure_label(:count), do: "Count"
  def measure_label(:sum), do: "Total"
  def measure_label(:avg), do: "Average"
  def measure_label(:min), do: "Lowest"
  def measure_label(:max), do: "Highest"

  # `:pm-to="BatchesPage with f"` on a chart: each point links to the target
  # with the FilterBar `f` set to the point's groups.
  defp chart_link(node, env, q, rows, period, columns) do
    case Enum.find(node.ext, &(&1.name == :to)) do
      nil ->
        {:ok, nil}

      %Directive{value: %To{} = to} = d ->
        chart_to(d, to, env, q.resolved.resource, rows, period, columns)

      %Directive{} = d ->
        {:error, [err(d, chart_to_help())]}
    end
  end

  defp chart_to_help,
    do:
      "A chart's `:pm-to` names the target and the `:pm-bind` name of its FilterBar, which each point sets to its groups: `:pm-to=\"BatchesPage with f\"`."

  defp chart_to(
         d,
         %To{with: {:truthy, %{names: [as]}}} = to,
         env,
         resource,
         rows,
         period,
         columns
       ) do
    if period != nil and columns == nil do
      {:error,
       [
         err(
           d,
           "The points of days, weeks or months have no link yet: a chart's `:pm-to` needs groups of a field."
         )
       ]}
    else
      fields = [
        if(period, do: nil, else: link_field(resource, rows)),
        link_field(resource, columns)
      ]

      with_list = for f <- fields, f != nil, do: {as, {:eq, %{names: [f], at: to.at}, nil}}

      with {:ok, to} <- PyroManiac.Template.Ash.Check.to(%{to | with: nil}, env),
           :ok <- with_lits(d, to),
           :ok <- chart_target(to, with_list) do
        {:ok,
         %{
           to: to,
           as: as,
           fields: fields,
           skip: [link_skip(resource, rows, period), link_skip(resource, columns, nil)]
         }}
      end
    end
  end

  defp chart_to(d, _to, _env, _resource, _rows, _period, _columns),
    do: {:error, [err(d, chart_to_help())]}

  defp with_lits(d, to) do
    if Enum.all?(to.resolved.params, &match?({_, {:lit, _, _, _, _}}, &1)),
      do: :ok,
      else:
        {:error,
         [err(d, "A chart's `:pm-to` takes literal route params, the same for every point.")]}
  end

  # The target is checked once it is compiled (the lowering checks it then).
  defp chart_target(%To{resolved: %{route: nil}}, _with), do: :ok

  defp chart_target(%To{resolved: %{module: module}}, with),
    do: PyroManiac.Template.Ash.Check.with_target(module, with, nil)

  # The field of the target's filter that a group sets: an attribute, or a
  # `belongs_to`'s attribute.
  defp link_field(_resource, nil), do: nil

  defp link_field(resource, field) do
    case PyroManiac.Aggregate.group_field(resource, field) do
      {:belongs_to, rel} -> rel.source_attribute
      _ -> field
    end
  end

  # The group keys without a link: none (`""`), and a `belongs_to`'s Other.
  defp link_skip(_resource, nil, _period), do: []
  defp link_skip(_resource, _field, period) when period != nil, do: []

  defp link_skip(resource, field, nil) do
    case PyroManiac.Aggregate.group_field(resource, field) do
      {:belongs_to, _} -> ["", "other"]
      _ -> [""]
    end
  end

  defp chart_measure(d, nil, _q),
    do:
      {:error,
       [
         err(
           d,
           "A chart's `:pm-read` needs its measure: `measure={sum(:volume_l)}` or `measure={count()}`."
         )
       ]}

  defp chart_measure(_d, %Attr{value: %Expr{quoted: quoted} = e}, q) do
    case quoted do
      {kind, _, []} when kind == :count ->
        {:ok, %{kind: :count, field: nil}}

      {kind, _, [field]} when kind in @kinds and is_atom(field) ->
        measure(q.resolved.resource, q.resolved.action, kind, field, e)

      _ ->
        {:error,
         [
           err(
             e,
             "`measure` is `count()`, or `sum(:field)`, `avg(:field)`, `min(:field)` or `max(:field)`."
           )
         ]}
    end
  end

  defp chart_measure(d, _attr, _q),
    do: {:error, [err(d, "`measure` is an expression: `measure={sum(:volume_l)}`.")]}

  defp group_attr(d, attrs, name, q) do
    case attrs[name] do
      %Attr{value: %Expr{quoted: field} = e}
      when is_atom(field) and field not in [nil, true, false] ->
        group_field(e, q.resolved.resource, field)

      nil ->
        {:error, [err(d, "This `:pm-read` groups its measure by a field: `#{name}={:stage}`.")]}

      %Attr{} = a ->
        {:error, [err(a, "`#{name}` names a field: `#{name}={:stage}`.")]}
    end
  end

  defp group_field(at, resource, field) do
    case PyroManiac.Aggregate.group_field(resource, field) do
      :error ->
        {:error,
         [
           err(
             at,
             "`#{field}` of #{Schema.short(resource)} cannot group: it is not an enum or a boolean attribute or a `belongs_to`."
           )
         ]}

      _ ->
        {:ok, field}
    end
  end

  # DataTable ----------------------------------------------------------------------------

  @doc """
  After a `:pm-read` on a DataTable checked: its columns' `summary={:sum}` and
  its `:pm-group` become an aggregate of the read (a `:grouped` directive
  beside it).
  """
  def check_table(d, %Query{} = q, %Component{} = node, env) do
    grouped? = Enum.any?(node.ext, &(&1.name == :group)) and table_group?(node, env)
    {slots, summaries, errors} = summaries(node.slots, q)
    rows = if grouped?, do: group_field_of(node)

    cond do
      errors != [] ->
        {:error, errors}

      summaries == [] and not grouped? ->
        {:ok, node}

      true ->
        with {:ok, rpc} <- aggregate_rpc(d, q),
             synthetic = synthetic(d, q, rpc, summaries, rows),
             :ok <- within_caps(d, synthetic.value) do
          {:ok, %{node | slots: slots, ext: node.ext ++ [synthetic]}}
        end
    end
  end

  defp synthetic(d, q, rpc, summaries, rows) do
    %Directive{
      name: :grouped,
      extension: PyroManiac.Template.Ash,
      value: table(d, q, rpc, summaries, rows),
      line: d.line,
      column: d.column
    }
  end

  defp summaries(slots, q) do
    Enum.reduce(slots, {[], [], []}, fn s, {slots, sums, errors} ->
      case summary(s, q) do
        nil -> {slots ++ [s], sums, errors}
        {:ok, s, sum} -> {slots ++ [s], sums ++ [sum], errors}
        {:error, e} -> {slots ++ [s], sums, errors ++ e}
      end
    end)
  end

  # The measures of a table: each summary's total, and with `rows` (the
  # field of `:pm-group`) the count and each summary by group.
  defp table(d, q, rpc, summaries, rows) do
    measure = fn name, kind, field, rows ->
      %{name: name, kind: kind, field: field, rows: rows, columns: nil}
    end

    totals = for m <- summaries, do: measure.("summary_#{m.id}", m.kind, m.field, nil)

    by_group =
      if rows,
        do:
          [measure.("group_count", :count, nil, rows)] ++
            for(m <- summaries, do: measure.("group_#{m.id}", m.kind, m.field, rows)),
        else: []

    %__MODULE__{
      kind: :table,
      resource: q.resolved.resource,
      action: q.resolved.action,
      rpc: rpc,
      query: q,
      read: d,
      measures: totals ++ by_group,
      summaries: Map.new(summaries, &{&1.id, &1}),
      count: if(rows, do: "group_count")
    }
  end

  defp range?(node), do: Enum.any?(node.ext, &(&1.name == :"visible-range"))

  defp group_field_of(node) do
    case Enum.find(node.ext, &(&1.name == :group)) do
      %Directive{value: %Group{field: f}} -> f
      %Directive{value: %Expr{quoted: f}} when is_atom(f) -> f
      _ -> nil
    end
  end

  # `summary={:sum}` on a `:pm-column` column: the column's id and its measure.
  defp summary(%SlotEntry{} = s, q) do
    case Enum.find(s.attrs, &(&1.name == "summary")) do
      %Attr{value: %Expr{quoted: kind} = e} when is_atom(kind) ->
        summary_of(s, Enum.find(s.ext, &(&1.name == :column)), kind, e, q)

      _ ->
        nil
    end
  end

  defp summary_of(s, %Directive{value: %{field: field}}, kind, e, q) when is_atom(field) do
    with {:ok, m} <- measure(q.resolved.resource, q.resolved.action, kind, field, e) do
      id = entry_id(s) || Atom.to_string(field)
      {:ok, %{s | attrs: Enum.reject(s.attrs, &(&1.name == "summary"))}, Map.put(m, :id, id)}
    end
  end

  defp summary_of(_s, _field, kind, e, _q) do
    {:error,
     [
       err(
         e,
         "`summary={:#{kind}}` belongs on a `:pm-column` column: `<:col :pm-column={:volume_l} summary={:sum} />`."
       )
     ]}
  end

  defp entry_id(%SlotEntry{attrs: attrs}) do
    case Enum.find(attrs, &(&1.name == "id")) do
      %Attr{value: {:string, id}} -> id
      %Attr{value: id} when is_binary(id) -> id
      _ -> nil
    end
  end

  @doc """
  Whether `:pm-group` groups a table's rows: no `:pm-visible-range` beside it, and the
  component's items have no day (`start`, `date`; a Gantt's items do).
  """
  def table_group?(%Component{} = node, env) do
    days? =
      case ir(node, env) do
        %{collections: [%{item: {:map, fields}} | _]} ->
          Enum.any?([:start, :date], &Keyword.has_key?(fields, &1))

        _ ->
          false
      end

    not days? and not range?(node)
  end

  def table_group?(_node, _env), do: false

  @doc "Checks `:pm-group` on a DataTable (without `:pm-visible-range`): an enum, a boolean or a `belongs_to`."
  def check_group(%Directive{value: %Group{}}, node, _env), do: {:ok, node}

  def check_group(%Directive{value: %Expr{quoted: field}} = d, %Component{} = node, env)
      when is_atom(field) and field not in [nil, true, false] do
    ir = ir(node, env)

    with :ok <- groups_prop(d, node, ir),
         {:ok, resource} <- read_resource(d, node),
         {:ok, group} <- table_group(d, resource, field) do
      {:ok, Extension.put(node, %{d | value: group})}
    end
  end

  def check_group(d, _node, _env),
    do:
      {:error,
       [err(d, "`:pm-group` names a field: `<DataTable :pm-read=\"...\" :pm-group={:stage}>`.")]}

  defp groups_prop(d, node, ir) do
    if (ir && Enum.any?(ir.props, &(&1.name == :groups))) and
         Enum.any?(ir.events, &(&1.name == :group_toggle)),
       do: :ok,
       else:
         {:error,
          [
            err(
              d,
              "#{short(node.module)} has no groups: `:pm-group` fills a component that takes `groups` (a DataTable, or a Gantt beside `:pm-visible-range`)."
            )
          ]}
  end

  defp read_resource(d, node) do
    case Enum.find(node.ext, &(&1.name == :read)) do
      %Directive{value: %Query{source: %{type: :action} = s}} ->
        case Schema.resource(s.module, s.alias) do
          {:ok, r} -> {:ok, r}
          {:error, m} -> {:error, [err(d, m)]}
        end

      %Directive{value: %Query{resolved: %{resource: r}}} when r != nil ->
        {:ok, r}

      _ ->
        {:error,
         [err(d, "`:pm-group` groups the rows of a `:pm-read` of a resource's action; add one.")]}
    end
  end

  defp table_group(d, resource, field) do
    case PyroManiac.Aggregate.group_field(resource, field) do
      {:belongs_to, rel} ->
        {:ok,
         %Group{
           field: field,
           attribute: rel.source_attribute,
           client: Schema.client(resource, rel.source_attribute),
           relationship: Schema.client(resource, field),
           dynamic: true
         }}

      {:attribute, attribute} ->
        {:ok,
         %Group{
           field: field,
           attribute: field,
           client: Schema.client(resource, field),
           values: group_values(attribute)
         }}

      :error ->
        {:error,
         [
           err(
             d,
             "`#{field}` of #{Schema.short(resource)} cannot group the rows: it is not an enum or a boolean attribute or a `belongs_to`."
           )
         ]}
    end
  end

  defp group_values(%{type: Ash.Type.Boolean}), do: []

  defp group_values(attribute) do
    for v <- PyroManiac.Aggregate.enum_values(attribute),
        do: %{id: to_string(v), label: PyroManiac.Aggregate.enum_label(attribute.type, v)}
  end

  # Export and import -------------------------------------------------------------------

  @doc "Checks `:pm-run={export(read, :csv)}` and `:pm-run={import(create, read)}`."
  def check_transfer(%Directive{value: %Transfer{}}, node, _env), do: {:ok, node}

  def check_transfer(%Directive{value: %Expr{quoted: {:export, _, args}} = e} = d, node, env) do
    with {:ok, read, format} <- export_args(args, e),
         {:ok, resource} <- read_of(read, e, env),
         {:ok, event} <- Actions.event(node, env, d) do
      transfer = %Transfer{
        kind: :export,
        resource: resource,
        read: read,
        format: format,
        event: event
      }

      {:ok, Extension.put(node, %{d | value: transfer})}
    end
  end

  def check_transfer(%Directive{value: %Expr{quoted: {:import, _, args}} = e} = d, node, env) do
    with {:ok, action, read} <- import_args(args, e),
         {:ok, resource} <- read_of(read, e, env),
         {:ok, rpc} <- import_rpc(resource, action, e),
         {:ok, event} <- Actions.event(node, env, d) do
      transfer = %Transfer{
        kind: :import,
        resource: resource,
        action: action,
        rpc: rpc,
        read: read,
        event: event,
        title: "Import #{plural(resource)}",
        upsert?: import_upsert?(resource, action),
        inputs: import_inputs(resource, action)
      }

      {:ok, Extension.put(node, %{d | value: transfer})}
    end
  end

  defp export_args([{read, _, ctx}, format], _e)
       when is_atom(read) and is_atom(ctx) and format in [:csv, :xlsx],
       do: {:ok, read, format}

  defp export_args(_args, e),
    do:
      {:error,
       [
         err(
           e,
           "`export` takes a read and a format: `export(batches, :csv)` or `export(batches, :xlsx)`."
         )
       ]}

  defp import_args([{action, _, c1}, {read, _, c2}], _e)
       when is_atom(action) and is_atom(c1) and is_atom(read) and is_atom(c2),
       do: {:ok, action, read}

  defp import_args(_args, e),
    do:
      {:error,
       [err(e, "`import` takes a create action and a read: `import(create, ingredients)`.")]}

  # The resource of a read's state bound in the template (`batches`).
  defp read_of(name, e, env) do
    var = %Expr{
      quoted: {name, [line: e.line, column: e.column], nil},
      source: Atom.to_string(name),
      line: e.line,
      column: e.column
    }

    with {:ok, %Expr{typed: typed}} <- Types.type_expr(var, env),
         {:map, fields} <- Types.base(Types.type_of(typed)),
         {:list, record} <- Keyword.get(fields, :rows),
         resource when resource != nil <- Schema.resource_of(record) do
      {:ok, resource}
    else
      _ ->
        {:error,
         [
           err(
             e,
             "`#{name}` is not a read of the template: name a `:pm-read` of a resource's action (`batches <- Batch.read`)."
           )
         ]}
    end
  end

  defp import_rpc(resource, action, e) do
    cond do
      not match?(%{type: :create}, Ash.Resource.Info.action(resource, action)) ->
        {:error,
         [
           err(
             e,
             "`import` runs a create action; #{Schema.short(resource)} has no create `#{action}`."
           )
         ]}

      not PyroManiac.Resource.Info.import?(resource, action) ->
        {:error,
         [
           err(
             e,
             "`#{action}` of #{Schema.short(resource)} is not open to imports. Add `expose #{inspect(action)}, import?: true`."
           )
         ]}

      rpc = Schema.rpc_function(resource, PyroManiac.Resource.Info.import_rpc_action(action)) ->
        {:ok, rpc}

      true ->
        {:error,
         [
           err(
             e,
             "`#{action}` of #{Schema.short(resource)} has no import RPC action. Add `PyroManiac.Domain.Typescript` (`mode :auto`) to its domain."
           )
         ]}
    end
  end

  # The import may update existing records: `import_upsert` of the `expose`.
  defp import_upsert?(resource, action),
    do: match?(%{import_upsert: id} when id != nil, Schema.exposed(resource, action))

  defp import_inputs(resource, action) do
    act = Ash.Resource.Info.action(resource, action)

    for name <- PyroManiac.Import.inputs(resource, action) do
      %{
        name: Atom.to_string(name),
        label: PyroManiac.Template.Ash.Lists.humanize(name),
        required: required?(resource, act, name)
      }
    end
  end

  defp required?(resource, act, name) do
    case Ash.Resource.Info.attribute(resource, name) do
      %{allow_nil?: false, default: nil} ->
        name not in (act.allow_nil_input || [])

      %{} ->
        false

      nil ->
        match?(%{allow_nil?: false, default: nil}, Enum.find(act.arguments, &(&1.name == name)))
    end
  end

  defp plural(resource) do
    case Ash.Resource.Info.plural_name(resource) do
      nil -> Schema.short(resource) |> Macro.underscore() |> String.replace("_", " ")
      name -> name |> to_string() |> String.replace("_", " ")
    end
  end
end
