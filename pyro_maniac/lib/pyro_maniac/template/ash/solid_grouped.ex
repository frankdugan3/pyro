defmodule PyroManiac.Template.Ash.SolidGrouped do
  @moduledoc """
  The Solid lowering of grouped numbers, export and import
  (`PyroManiac.Template.Ash.Grouped`), through `createAggregate`,
  `createExport` and `createImport` of `pyro-maniac-solid`:

      const aggregateL4C9 = createAggregate({
        action: "aggregateReadBatches",
        resource: "MyApp.Batch",
        measures: [{ name: "value", kind: "sum", field: "volume_l", rows: "stage", columns: null }],
        filter: () => allOf([...]),
        realtime: true,
        channel: "MyAppWeb.TodayPage",
      });

      <BarChart data={aggregateL4C9.series("value")} loading={aggregateL4C9.busy()} />

  A Metric gets `value("value")`, a PivotTable its headers, cells and
  totals. A DataTable's aggregate takes the filter and the arguments of its
  read; a column's summary is `text("summary_<column>")`, the groups
  `tableGroups(readL4C9)` (the count `group_count`, the summaries
  `group_<column>`).
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, SlotEntry}
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.Boards.{Group, Range}
  alias PyroManiac.Template.Ash.{Grouped, Query, Solid, SolidLists}
  alias PyroManiac.Template.Ash.Grouped.Transfer

  @doc "Lowers `:pm-aggregate`, a `:grouped` (a chart's or a table's read), and `:pm-run` of a transfer."
  def lower(%Directive{} = d, node, ctx) do
    ctx = Map.put_new_lazy(ctx, :lists, fn -> SolidLists.info(ctx) end)
    lower_one(d, node, ctx)
  end

  @doc """
  The accessor of an `:pm-aggregate`'s name in the whole template: its value,
  0 until the call answers (`const aggregateL4C9Value = () =>
  aggregateL4C9.value("value") ?? 0;`).
  """
  def bound(%Directive{name: :aggregate, value: %Grouped{name: name}} = d)
      when is_atom(name) and name != nil,
      do: %{name => value_const(d)}

  def bound(_d), do: %{}

  defp value_const(d), do: Solid.const(d) <> "Value"

  @doc "The sort texts before a read's own: a grouped table's rows by their group."
  def sort(%Component{ext: ext}) do
    if Enum.any?(ext, &match?(%Directive{value: %Range{}}, &1)),
      do: [],
      else:
        Enum.flat_map(ext, fn
          %Directive{value: %Group{client: client}} -> [client]
          _ -> []
        end)
  end

  def sort(_node), do: []

  defp lower_one(%Directive{value: %Grouped{} = g} = d, node, ctx) do
    name = Solid.const(d)

    source =
      case g.read do
        %Directive{} = read ->
          read = Solid.const(read)
          ["filter: () => #{read}.filter()", "input: () => #{read}.input()"]

        nil ->
          Solid.filter_options(g.query, ctx) ++ Solid.input_options(g.query, ctx)
      end

    options =
      [
        ~s(action: #{Jason.encode!(g.rpc)}),
        ~s(resource: #{Jason.encode!(inspect(g.resource))}),
        "measures: " <> Jason.encode!(Enum.map(g.measures, &measure_json/1))
      ] ++
        formats(g) ++
        if(g.keep_empty, do: ["keepEmpty: true"], else: []) ++
        source ++
        ["realtime: true", "channel: #{Jason.encode!(channel(ctx))}"]

    lines =
      ["const #{name} = createAggregate({"] ++
        Enum.map(options, &"  #{&1},") ++ ["});"] ++ value_line(d, g, name)

    used = ["createAggregate"] ++ helpers_in(Enum.join(options, "\n"))

    node = if g.kind == :table, do: summaries(node, d), else: node
    g = %{g | link: link_json(g.link, d, ctx)}

    %{
      node: put_attrs(node, attrs(g, name, node) ++ period(g, node) ++ zero(g, node)),
      setup: lines,
      imports: [~s(import { #{Enum.join(Enum.uniq(used), ", ")} } from "#{Solid.package()}";)]
    }
  end

  defp lower_one(%Directive{name: :run, value: %Transfer{kind: :export} = t} = d, node, ctx) do
    name = Solid.const(d)
    read = read_of!(t.read, d, ctx)
    export_open!(read, d, ctx)
    {_aggregate, export} = PyroManiac.Resource.Info.read_rpc_actions(read.value.resolved.action)
    rpc = PyroManiac.Template.Ash.Schema.rpc_function(t.resource, export)

    options = [
      ~s(action: #{Jason.encode!(rpc)}),
      ~s(format: #{Jason.encode!(Atom.to_string(t.format))}),
      "columns: " <> Jason.encode!(columns(read, ctx)),
      "read: () => #{Solid.const(read)}"
    ]

    lines = ["const #{name} = createExport({"] ++ Enum.map(options, &"  #{&1},") ++ ["});"]

    node =
      node
      |> put_attrs([{"on_#{t.event}", helper("#{name}.handler")}])
      |> busy(helper("#{name}.busy", [], :boolean))

    %{
      node: node,
      setup: lines,
      imports: [~s(import { createExport } from "#{Solid.package()}";)]
    }
  end

  defp lower_one(%Directive{name: :run, value: %Transfer{kind: :import} = t} = d, node, _ctx) do
    name = Solid.const(d)

    options =
      [
        ~s(action: #{Jason.encode!(t.rpc)}),
        ~s(resource: #{Jason.encode!(inspect(t.resource))}),
        ~s(title: #{Jason.encode!(t.title)}),
        "inputs: " <> Jason.encode!(t.inputs)
      ] ++ if(t.upsert?, do: ["upsert: true"], else: [])

    lines = ["const #{name} = createImport({"] ++ Enum.map(options, &"  #{&1},") ++ ["});"]

    %{
      node: put_attrs(node, [{"on_#{t.event}", helper("#{name}.handler")}]),
      setup: lines,
      imports: [~s(import { createImport } from "#{Solid.package()}";)]
    }
  end

  defp lower_one(_d, node, _ctx), do: %{node: node}

  defp value_line(d, %Grouped{kind: :metric, name: name} = g, c)
       when is_atom(name) and name != nil do
    case g.measures do
      [%{kind: :count} | _] ->
        [~s|const #{value_const(d)} = () => Math.round(#{c}.value("value") ?? 0);|]

      _ ->
        [~s|const #{value_const(d)} = () => #{c}.value("value") ?? 0;|]
    end
  end

  defp value_line(_d, _g, _c), do: []

  defp measure_json(m) do
    %{
      "name" => m.name,
      "kind" => Atom.to_string(m.kind),
      "field" => m.field && Atom.to_string(m.field),
      "rows" => m[:rows] && Atom.to_string(m.rows),
      "columns" => m[:columns] && Atom.to_string(m.columns)
    }
    |> then(&if(m[:read], do: Map.put(&1, "read", Atom.to_string(m.read)), else: &1))
    |> then(
      &if(m[:period],
        do: Map.merge(&1, %{"period" => Atom.to_string(m.period), "periods" => m.periods}),
        else: &1
      )
    )
  end

  # The link of each point of a chart (`:pm-to="BatchesPage with f"`): the
  # spec of `pyroManiacHref`, whose values 0 and 1 are the point's row and
  # column, and the group keys without a link, as JSON.
  defp link_json(nil, _d, _ctx), do: nil

  defp link_json(%{to: to} = link, d, ctx) do
    r = checked_route(to, link, d, ctx)

    with_values =
      for {field, i} <- Enum.with_index(link.fields), field != nil do
        [Atom.to_string(link.as), Atom.to_string(field), "eq", %{"$" => i}]
      end

    params =
      Map.new(r.params, fn {name, {:lit, _, v, _, _}} -> {Atom.to_string(name), lit_value(v)} end)

    spec = %{"route" => r.route, "params" => params, "with" => with_values, "open" => "page"}
    Jason.encode!(%{"href" => Jason.encode!(spec), "skip" => link.skip})
  end

  defp lit_value(v) when is_atom(v), do: Atom.to_string(v)
  defp lit_value(v), do: v

  # A target that was compiling when the chart was checked is checked now.
  defp checked_route(%{resolved: %{route: nil} = r} = to, link, d, ctx) do
    with_list =
      for f <- link.fields, f != nil, do: {link.as, {:eq, %{names: [f], at: to.at}, nil}}

    with {:ok, route} <- PyroManiac.Template.Ash.Check.target(to),
         :ok <- PyroManiac.Template.Ash.Check.with_target(r.module, with_list, nil) do
      %{r | route: route}
    else
      {:error, [%{message: message} | _]} ->
        Pyro.Dsl.Error.raise!(
          code: :template_type,
          module: ctx[:module],
          path: [:component, :template],
          location: Pyro.Dsl.Error.source_location(ctx[:file] || "nofile", d.line, d.column),
          why: message,
          fix:
            "link to a page with a route and a FilterBar `:pm-bind` that filters by the chart's fields."
        )
    end
  end

  defp checked_route(%{resolved: r}, _link, _d, _ctx), do: r

  # The bucket of a chart's dates (`by={week(:brew_date)}`) fills its `period`.
  defp period(%Grouped{period: period}, %Component{module: module} = node) when period != nil do
    if Enum.any?(Pyro.Component.Info.ir(module).props, &(&1.name == :period)) and
         not Enum.any?(node.attrs, &(&1.name == "period")),
       do: [{"period", lit(Atom.to_string(period))}],
       else: []
  end

  defp period(_g, _node), do: []

  # A count or a sum starts its value axis at 0 (`zero`), so a chart of
  # counts and volumes is not cut; an average, a low or a high fits the data.
  defp zero(%Grouped{measures: [_ | _] = measures}, %Component{} = node) do
    if Enum.all?(measures, &(&1.kind in [:count, :sum])) and has_prop?(node, "zero") and
         not Enum.any?(node.attrs, &(&1.name == "zero")),
       do: [{"zero", {:lit, :boolean, true}}],
       else: []
  end

  defp zero(_g, _node), do: []

  # The formats of the measures whose field has a meaning (ash_localize): a
  # sum of a volume is a volume (`formats: { summary_volume: { type: "unit", ... } }`).
  defp formats(g) do
    formats = measure_formats(g)
    if formats == %{}, do: [], else: ["formats: " <> Jason.encode!(formats)]
  end

  defp measure_formats(%Grouped{resource: resource, measures: measures}) do
    for %{kind: kind, field: field, name: name} <- measures,
        kind in [:sum, :avg, :min, :max] and is_atom(field) and field != nil,
        %{type: type} = f <- [Elixir.Ash.Resource.Info.field(resource, field)],
        options =
          PyroManiac.Localize.present_options(
            PyroManiac.Localize.meaning(type, Map.get(f, :constraints) || [])
          ),
        options != nil,
        into: %{},
        do: {name, options}
  end

  defp channel(ctx), do: if(ctx[:module], do: inspect(ctx.module), else: "template")

  defp helpers_in(text) do
    for name <- ~w(allOf anyOf sortInput pageOf), String.contains?(text, name <> "("), do: name
  end

  # The props of the component ----------------------------------------------------------

  defp attrs(%Grouped{kind: :metric, props: %{value: nil}}, _c, _node), do: []

  defp attrs(%Grouped{kind: :metric, props: %{value: prop} = props} = g, c, node) do
    previous =
      if props[:previous],
        do: [{props.previous, helper("#{c}.value", [lit("previous")])}],
        else: []

    [{prop, helper("#{c}.value", [lit("value")])}] ++
      previous ++ unit(g, c, node) ++ loading(c, node)
  end

  defp attrs(%Grouped{kind: :series, props: %{value: prop}} = g, c, node),
    do:
      [{prop, helper("#{c}.series", [lit("value")] ++ link_arg(g))}] ++
        unit(g, c, node) ++ loading(c, node)

  defp attrs(%Grouped{kind: :pivot} = g, c, node) do
    pivot =
      for {prop, method, linked?} <- [
            {"row_headers", "rowHeaders", true},
            {"column_headers", "columnHeaders", true},
            {"cells", "cells", true},
            {"row_totals", "rowTotals", false},
            {"column_totals", "columnTotals", false},
            {"total", "value", false}
          ],
          has_prop?(node, prop),
          do:
            {prop,
             helper("#{c}.#{method}", [lit("value")] ++ if(linked?, do: link_arg(g), else: []))}

    pivot ++ unit(g, c, node) ++ loading(c, node)
  end

  # A series for each measure (`measure={[min(:value), max(:value)]}`).
  defp attrs(%Grouped{kind: :measures, measures: measures} = g, c, node) do
    names = {:list_lit, {:list, :string}, Enum.map(measures, &lit(&1.name))}

    labels =
      {:list_lit, {:list, :string},
       Enum.map(
         measures,
         &helper("pyro_maniac_t", [lit(Grouped.measure_label(&1.kind))], :string)
       )}

    [
      {"row_headers", helper("#{c}.rowHeaders", [lit(hd(measures).name)])},
      {"column_headers", helper("#{c}.measureHeaders", [names, labels])},
      {"cells", helper("#{c}.measureCells", [names])}
    ] ++
      unit(%{g | measures: [%{hd(measures) | name: "value"}]}, c, node, hd(measures).name) ++
      loading(c, node)
  end

  defp attrs(%Grouped{kind: :table} = g, c, _node) do
    if g.count,
      do: [{"groups", helper("#{c}.tableGroups", [{:param, :any, Ash.hidden(g.read)}])}],
      else: []
  end

  # A sum of a unit (ash_localize) gives a component's `unit` the unit's name
  # in the page's locale ("l"), unless the caller sets it.
  defp unit(g, c, %Component{module: module} = node, measure \\ "value") do
    if match?(%{"type" => "unit"}, measure_formats(g)["value"]) and
         Enum.any?(Pyro.Component.Info.ir(module).props, &(&1.name == :unit)) and
         not Enum.any?(node.attrs, &(&1.name == "unit")),
       do: [{"unit", helper("#{c}.unit", [lit(measure)])}],
       else: []
  end

  defp has_prop?(%Component{module: module}, prop),
    do: Enum.any?(Pyro.Component.Info.ir(module).props, &(Atom.to_string(&1.name) == prop))

  defp link_arg(%Grouped{link: nil}), do: []
  defp link_arg(%Grouped{link: json}), do: [lit(json)]

  defp loading(c, %Component{module: module}) do
    if Enum.any?(Pyro.Component.Info.ir(module).props, &(&1.name == :loading)),
      do: [{"loading", helper("#{c}.busy", [], :boolean)}],
      else: []
  end

  defp lit(text), do: {:lit, :string, text}

  defp helper(name, args \\ [], type \\ :any), do: {:helper, type, String.to_atom(name), args}

  defp busy(%Component{module: module} = node, typed) do
    if Enum.any?(Pyro.Component.Info.ir(module).props, &(&1.name == :busy)),
      do: put_attrs(node, [{"busy", typed}]),
      else: node
  end

  defp busy(node, _typed), do: node

  defp put_attrs(node, pairs) do
    attrs =
      Enum.map(pairs, fn {name, typed} ->
        %Attr{
          name: name,
          value: %Expr{typed: typed, source: "", line: node.line, column: node.column},
          line: node.line,
          column: node.column
        }
      end)

    names = Enum.map(attrs, & &1.name)
    %{node | attrs: Enum.reject(node.attrs, &(&1.name in names)) ++ attrs}
  end

  # A table's summaries are in its columns.
  defp summaries(%Component{} = node, %Directive{value: %Grouped{kind: :table} = g} = d) do
    c = Solid.const(d)

    slots =
      Enum.map(node.slots, fn %SlotEntry{} = s ->
        case column_id(s) do
          id when is_map_key(g.summaries, id) ->
            put_attrs(s, [{"summary", helper("#{c}.text", [lit("summary_#{id}")], :string)}])

          _ ->
            s
        end
      end)

    %{node | slots: slots}
  end

  defp column_id(%SlotEntry{attrs: attrs} = s) do
    case Enum.find(attrs, &(&1.name == "id")) do
      %Attr{value: {:string, id}} ->
        id

      _ ->
        case Enum.find(s.ext, &(&1.name == :column)) do
          %Directive{value: %{field: field}} when is_atom(field) -> Atom.to_string(field)
          _ -> nil
        end
    end
  end

  # Export ------------------------------------------------------------------------------

  defp read_of!(name, d, ctx) do
    found =
      for {%Directive{extension: Ash, name: :read, value: %Query{name: ^name, resolved: r}} = read,
           _node} <- Extension.occurrences(ctx.component.template),
          r != nil,
          do: read

    case found do
      [read | _] ->
        read

      [] ->
        Pyro.Dsl.Error.raise!(
          code: :template_type,
          module: ctx[:module],
          path: [:component, :template],
          location: Pyro.Dsl.Error.source_location(ctx[:file] || "nofile", d.line, d.column),
          why: "`#{name}` is not a `:pm-read` of this template.",
          fix: "name the read that the export takes: `export(batches, :csv)`."
        )
    end
  end

  # A read open to exports: exposed with `export? true`.
  defp export_open!(%Directive{value: %Query{resolved: r}}, d, ctx) do
    if !PyroManiac.Resource.Info.export?(r.resource, r.action) do
      Pyro.Dsl.Error.raise!(
        code: :template_type,
        module: ctx[:module],
        path: [:component, :template],
        location: Pyro.Dsl.Error.source_location(ctx[:file] || "nofile", d.line, d.column),
        why:
          "`#{r.action}` of #{PyroManiac.Template.Ash.Schema.short(r.resource)} is not open to exports.",
        fix: "add `export? true` to its `expose` (`expose #{inspect(r.action)}, export?: true`)."
      )
    end
  end

  # The `:pm-column` columns of the components that the read fills.
  defp columns(read, ctx) do
    for {%Directive{name: :read} = r, %Component{} = node} <-
          Extension.occurrences(ctx.component.template),
        r.line == read.line and r.column == read.column,
        %SlotEntry{} = s <- node.slots,
        %Directive{name: :column, value: %{field: field}} <- s.ext,
        is_atom(field) do
      label =
        case Enum.find(s.attrs, &(&1.name == "label")) do
          %Attr{value: {:string, text}} -> text
          _ -> PyroManiac.Template.Ash.Lists.humanize(field)
        end

      %{"field" => Atom.to_string(field), "label" => label}
    end
  end
end
