defmodule PyroManiac.Template.Ash.SolidLists do
  @moduledoc """
  The Solid lowering of the list values (`PyroManiac.Template.Ash.Lists`).

  Each `:pm-bind` is a value of `pyro-maniac-solid` in the component's setup,
  before every read (the first directive of the template writes them all):

      const f = pyroCreateFilterValue({ key: "f", fields: {...}, searches: {...} });
      const table = pyroCreateTableValue({ key: "table", sort: { brew_date: "brewDate" }, optional: ["notes"] });
      const pager = pyroCreatePageValue({ key: "pager", size: 25 });
      const s = pyroCreateSortValue({ key: "s", fields: [{ key: "name", client: "name", label: pyroManiacT("Name") }] });

  The template reads `f` as `f.value()`. The component's declared prop
  and events are wired to the value (`value={f.value()}
  onChange={f.on().change}`), a read takes it (`filter: () =>
  pyroAllOf([f.filter()])`, `sort: () => pyroSortInput([table.sortInput(),
  ...])`, `page: () => pyroPageOf(pager.value(), true)`), and
  `pyroFollowRead(read, { page: pager, resets: [f, table.sort] })` fills the
  pager's total and sends it back to page 1 when the filter or the sort
  changes.
  """

  alias Pyro.IR.Names
  alias Pyro.Template.{Attr, Component, Directive, Element, Expr, Extension, If, Slot, SlotEntry}
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Lists, Query, Schema}

  # What the lowering knows -------------------------------------------------------

  @doc """
  The list values of the component of a lowering `ctx`: `%{as: %{name =>
  %{kind:, node:, ir:, directive:}}, reads: [{directive, node}], passed:
  %{arg => [name]}}`, with `passed` the variables that the fragment calls
  pass to each arg (`<.late f={g} />`), so a fragment's read that takes
  `{f}` follows the FilterBar `:pm-bind="g"`.
  """
  def info(ctx) do
    pairs =
      for {%Directive{extension: Ash} = d, node} <- Extension.occurrences(all_nodes(ctx)),
          do: {d, node}

    as =
      for {%Directive{name: :bind, value: name} = d, %Component{module: m} = node} <- pairs,
          ir = ir(m),
          kind = Lists.kind(ir),
          kind != nil,
          into: %{},
          do: {name, %{kind: kind, node: node, ir: ir, directive: d}}

    urls =
      for {%Directive{name: :bind, value: name} = d, %Component{module: m} = node} <- pairs,
          is_atom(name),
          ir = ir(m),
          Lists.bind_kind(ir) == :value,
          into: %{},
          do: {name, %{kind: :url, node: node, ir: ir, directive: d}}

    reads = for {%Directive{name: :read, value: %Query{}} = d, node} <- pairs, do: {d, node}
    %{as: Map.merge(urls, as), reads: reads, passed: passed_args(ctx)}
  end

  # `%{arg => [name]}`: the variables that the fragment calls pass to args.
  defp passed_args(ctx) do
    for %Pyro.Template.FragmentCall{attrs: attrs} <- fragment_calls(ctx),
        %Attr{name: arg, value: %Expr{typed: {:var, _, var}}} <- attrs,
        reduce: %{} do
      acc -> Map.update(acc, String.to_atom(arg), [var], &Enum.uniq(&1 ++ [var]))
    end
  end

  defp ir(module) do
    if Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module)
  end

  defp all_nodes(ctx) do
    fragments = (ctx.component.fragments || %{}) |> Enum.sort_by(&elem(&1, 0))
    ctx.component.template ++ Enum.flat_map(fragments, fn {_, f} -> f.nodes end)
  end

  @doc "The const of an `:pm-bind` name (`f`, `lateFilter`)."
  def const(name), do: Names.camel(name)

  @doc "The accessor of an `:pm-bind` name in the whole template."
  def bound(name), do: %{name => const(name) <> ".value"}

  # The setup ---------------------------------------------------------------------

  @doc """
  Adds the setup of every list value to the lowering of `d` when `d` is
  the first directive of the extension that the template lowers.
  """
  def with_values(result, %Directive{} = d, ctx) do
    if first?(d, ctx) do
      info = Map.get(ctx, :lists) || info(ctx)
      {lines, used} = values_setup(info, ctx)

      imports =
        if used == [],
          do: [],
          else: [~s(import { #{Enum.join(used, ", ")} } from "#{package()}";)]

      result
      |> Map.update(:setup, lines, &(lines ++ &1))
      |> Map.update(:imports, imports, &(imports ++ &1))
    else
      result
    end
  end

  defp package, do: PyroManiac.Template.Ash.Solid.package()

  defp first?(d, ctx) do
    case Enum.find(order(all_nodes(ctx)), &(&1.extension == Ash)) do
      %Directive{} = first ->
        {first.name, first.line, first.column} == {d.name, d.line, d.column}

      nil ->
        false
    end
  end

  # The directives in the order of `Pyro.Template.Extension.lower/3`.
  defp order(nodes), do: Enum.flat_map(nodes, &order_node/1)

  defp order_node(%If{then: then, else: else_}),
    do: order_node(then) ++ if(else_, do: order_node(else_), else: [])

  defp order_node(%Pyro.Template.For{body: body}), do: order_node(body)

  defp order_node(%Component{} = n),
    do:
      n.ext ++
        order(n.children) ++ Enum.flat_map(n.slots, fn s -> s.ext ++ order(s.children) end)

  defp order_node(%Element{} = n), do: n.ext ++ order(n.children)
  defp order_node(%Slot{} = n), do: order(n.children)
  defp order_node(_), do: []

  defp values_setup(info, ctx) do
    presenter? =
      Enum.any?(order(all_nodes(ctx)), fn
        %Directive{extension: Ash, name: name} when name in [:column, :field] -> true
        _ -> false
      end)

    {lines, used} =
      info.as
      |> Enum.sort_by(fn {_, a} -> {a.directive.line, a.directive.column} end)
      |> Enum.map(fn {name, a} -> value_setup(name, a, info, ctx) end)
      |> Enum.unzip()

    presenter =
      if presenter?,
        do: {["const pyroPresenter = pyroUsePresenter();"], ["usePresenter"]},
        else: {[], []}

    {elem(presenter, 0) ++ Enum.concat(lines), elem(presenter, 1) ++ Enum.concat(used)}
  end

  defp store(name, ctx),
    do: "#{if ctx[:module], do: inspect(ctx.module), else: "template"}:#{name}"

  defp object(name, fun, fields) do
    ["const #{const(name)} = #{Names.pyro(fun)}({"] ++
      Enum.map(fields, fn {k, v} -> "  #{k}: #{v}," end) ++ ["});"]
  end

  defp value_setup(name, %{kind: :filter} = a, info, ctx) do
    fields = filter_fields(name, info)

    wheres =
      for s <- a.node.slots,
          %Directive{name: :where, value: %{condition: _} = w} <-
            Enum.filter(s.ext, &(&1.name == :where)),
          do: {entry_text(s, "name"), w}

    searches =
      for {search, %{condition: c} = w} <- wheres,
          do:
            "#{Jason.encode!(search)}: (#{search_param(w)}) => (#{PyroManiac.Template.Ash.Solid.condition_ts(c, ctx)})"

    named =
      for {search, w} <- wheres,
          inputs = Map.get(w, :inputs, []),
          inputs != [],
          do: "#{Jason.encode!(search)}: #{Jason.encode!(Enum.map(inputs, &Atom.to_string/1))}"

    named = if named == [], do: [], else: [inputs: "{ " <> Enum.join(named, ", ") <> " }"]

    presets =
      case Enum.find(a.node.ext, &(&1.name == :"saved-filters")) do
        %Directive{value: value} -> presets_options(value)
        nil -> []
      end

    editor? = a.ir != nil and editor?(a.ir)

    lines =
      object(
        name,
        "createFilterValue",
        [
          key: Jason.encode!(Atom.to_string(name)),
          store: Jason.encode!(store(name, ctx)),
          fields: fields_ts(fields),
          searches: "{ " <> Enum.join(searches, ", ") <> " }"
        ] ++
          named ++
          presets ++
          if(editor?, do: [editor: "true"], else: []) ++
          editor_facets(editor?, name, a.node, info)
      )

    # A search's condition calls the helpers of an `and` or an `or` (`anyOf`).
    helpers = PyroManiac.Template.Ash.Solid.helpers_in(Enum.join(searches, "\n"))
    {lines, ["createFilterValue" | helpers]}
  end

  # `:pm-bind`: the value when the URL has none is the first tab's (the `value`
  # of the component's first child that has one); `values`, the children's
  # values in order, place the commands Next view and Previous view.
  defp value_setup(name, %{kind: :url} = a, _info, _ctx) do
    values = choice_values(a.node)

    {object(name, "createChoiceValue",
       key: Jason.encode!(Atom.to_string(name)),
       initial: Jason.encode!(List.first(values, "")),
       values: Jason.encode!(values)
     ), ["createChoiceValue"]}
  end

  defp value_setup(name, %{kind: :page} = a, info, ctx) do
    %{size: size_prop} = Lists.lv(a.ir, :page)

    size =
      case size_prop && Enum.find(a.node.attrs, &(&1.name == Atom.to_string(size_prop))) do
        %Attr{value: %Expr{typed: typed}} when typed != nil ->
          ctx.ts.(typed)

        _ ->
          case size_prop && Enum.find(a.ir.props, &(&1.name == size_prop)) do
            %{default: n} when is_integer(n) -> Integer.to_string(n)
            _ -> "25"
          end
      end

    keyset = if keyset_pager?(name, info), do: [keyset: "true"], else: []

    {object(
       name,
       "createPageValue",
       [key: Jason.encode!(Atom.to_string(name)), size: size] ++ keyset
     ), ["createPageValue"]}
  end

  defp value_setup(name, %{kind: :table} = a, info, ctx) do
    sorted? = sort_referenced?(name, info)

    sort =
      for s <- a.node.slots,
          %Directive{name: :column, value: %{sortable: true} = f} <-
            Enum.filter(s.ext, &(&1.name == :column)),
          sorted?,
          do:
            "#{Jason.encode!(entry_text(s, "id") || Atom.to_string(f.field))}: #{Jason.encode!(f.client)}"

    optional =
      for s <- a.node.slots,
          %Directive{name: :visibility, value: {:visibility, :optional}} <-
            Enum.filter(s.ext, &(&1.name == :visibility)),
          id = entry_text(s, "id"),
          id != nil,
          do: Jason.encode!(id)

    select? = Enum.any?(a.node.ext, &(&1.name == :selectable))

    # The ids of the columns, in the template's order: the user's order
    # (`column_move`) starts from it.
    ids =
      for s <- a.node.slots,
          id = entry_text(s, "id"),
          id != nil,
          do: Jason.encode!(id)

    lines =
      object(
        name,
        "createTableValue",
        [
          key: Jason.encode!(Atom.to_string(name)),
          store: Jason.encode!(store(name, ctx)),
          sort: "{ " <> Enum.join(sort, ", ") <> " }",
          optional: "[" <> Enum.join(optional, ", ") <> "]",
          columns: "[" <> Enum.join(Enum.uniq(ids), ", ") <> "]"
        ] ++
          if(select?, do: [select: "true"], else: []) ++
          if(Lists.expands?(a.node, a.ir), do: [expand: "true"], else: [])
      )

    {lines, ["createTableValue"]}
  end

  # A SortMenu: the fields that the first read that takes `{s}` sorts by
  # (its `expose`), with their labels.
  defp value_setup(name, %{kind: :sort}, info, _ctx) do
    fields =
      case Enum.find(info.reads, fn {%Directive{value: q}, _} ->
             Enum.any?(q.sort, &(sort_name(&1) == name))
           end) do
        {%Directive{value: %Query{resolved: %{resource: resource, action: action}}}, _} ->
          expose = Schema.exposed(resource, action)

          keys =
            Elixir.Ash.Resource.Info.primary_key(resource) ++
              for(
                %{type: :belongs_to} = r <- Elixir.Ash.Resource.Info.relationships(resource),
                do: r.source_attribute
              )

          for field <- (expose && expose.sort) || [],
              is_atom(field),
              field not in keys,
              {:ok, _} <- [Schema.field(resource, [field])] do
            "{ key: #{Jason.encode!(Atom.to_string(field))}, client: #{Jason.encode!(Schema.client(resource, field))}, label: pyroManiacT(#{Jason.encode!(PyroManiac.Info.field_label(field))}) }"
          end

        _ ->
          []
      end

    {object(name, "createSortValue",
       key: Jason.encode!(Atom.to_string(name)),
       fields: "[" <> Enum.join(fields, ", ") <> "]"
     ), ["createSortValue"]}
  end

  # `:pm-search-counts` on a FilterBar with the condition editor: the editor counts the
  # values of a field when it opens, by the aggregate of the read that takes
  # the filter (`:pm-search-counts` checks that it has one).
  defp editor_facets(false, _name, _node, _info), do: []

  defp editor_facets(true, name, node, info) do
    with true <- Enum.any?(node.ext, &(&1.name == :"search-counts")),
         {:ok, resource, rpc} <- aggregate_read(name, info) do
      [
        facets: "{ action: #{Jason.encode!(rpc)}, resource: #{Jason.encode!(inspect(resource))} }"
      ]
    else
      _ -> []
    end
  end

  # `{:ok, resource, rpc}`, `{:not_aggregate, resource, action}` (the read
  # that takes the filter is not exposed with `aggregate? true`), or `:error`
  # (no read takes it).
  defp aggregate_read(as, info) do
    with {%Directive{value: %Query{resolved: %{resource: resource, action: action}}}, _} <-
           Enum.find(info.reads, fn {r, _} -> as in filter_names(r.value, info) end) do
      with true <- PyroManiac.Resource.Info.aggregate?(resource, action),
           {aggregate, _export} = PyroManiac.Resource.Info.read_rpc_actions(action),
           rpc when is_binary(rpc) <- Schema.rpc_function(resource, aggregate) do
        {:ok, resource, rpc}
      else
        _ -> {:not_aggregate, resource, action}
      end
    else
      _ -> :error
    end
  end

  # `:pm-saved-filters="client"`, or `"server MyApp.FilterPreset"`: the RPC functions
  # of the preset resource's actions.
  defp presets_options(:client), do: [presets: Jason.encode!("client")]

  defp presets_options({:server, resource, rpc}) do
    [
      presets: Jason.encode!("server"),
      presetsRpc:
        "{ " <>
          Enum.map_join(rpc, ", ", fn {key, fun} -> "#{key}: #{Jason.encode!(fun)}" end) <>
          " }",
      presetsResource: Jason.encode!(inspect(resource))
    ]
  end

  defp presets_options(_other), do: []

  @doc """
  Lowers `:pm-search-counts` on a FilterBar with `:pm-bind`: one call of the aggregate
  action of the first read that takes the filter counts the records of
  each quick search (a `:pm-where` without input) with the rest of the
  filter, and fills each search entry's `count`.

      const facetsL4C9 = pyroCreateAggregate({
        action: "aggregateReadBatches",
        measures: () => [{ name: "late", kind: "count", filter: f.searchFilter("late") ?? null }],
        filter: () => f.filter(),
      });
  """
  def lower_facets(%Directive{} = d, %Component{} = node, ctx) do
    info = Map.get(ctx, :lists) || info(ctx)
    %Directive{value: as} = Enum.find(node.ext, &(&1.name == :bind))
    {resource, rpc} = facets_read!(d, as, info, ctx)
    name = PyroManiac.Template.Ash.Solid.const(d)
    f = const(as)

    searches =
      for s <- node.slots,
          %Directive{name: :where, value: %{condition: _} = w} <- s.ext,
          not Map.get(w, :input, false) and Map.get(w, :inputs, []) == [],
          search = entry_text(s, "name"),
          search != nil,
          do: {s, search}

    measures =
      Enum.map_join(searches, ", ", fn {_s, search} ->
        ~s|{ name: #{Jason.encode!(search)}, kind: "count", filter: #{f}.searchFilter(#{Jason.encode!(search)}) ?? null }|
      end)

    lines =
      [
        "const #{name} = pyroCreateAggregate({",
        "  action: #{Jason.encode!(rpc)},",
        "  resource: #{Jason.encode!(inspect(resource))},",
        "  measures: () => [#{measures}],",
        "  filter: () => #{f}.filter(),",
        "  realtime: true,",
        "  channel: #{Jason.encode!(if(ctx[:module], do: inspect(ctx.module), else: "template"))},",
        "});"
      ]

    by_entry = Map.new(searches, fn {s, search} -> {{s.line, s.column}, search} end)

    slots =
      Enum.map(node.slots, fn %SlotEntry{} = s ->
        case Map.get(by_entry, {s.line, s.column}) do
          nil ->
            s

          search ->
            count = %Attr{
              name: "count",
              value: %Expr{
                typed: {:helper, :any, :"#{name}.value", [{:lit, :string, search}]},
                source: "",
                line: s.line,
                column: s.column
              },
              line: s.line,
              column: s.column
            }

            %{s | attrs: Enum.reject(s.attrs, &(&1.name == "count")) ++ [count]}
        end
      end)

    %{
      node: %{node | slots: slots},
      setup: lines,
      imports: [~s(import { createAggregate } from "#{package()}";)]
    }
  end

  defp facets_read!(d, as, info, ctx) do
    fail = fn why, fix ->
      Pyro.Dsl.Error.raise!(
        code: :template_type,
        module: ctx[:module],
        path: [:component, :template],
        location: Pyro.Dsl.Error.source_location(ctx[:file] || "nofile", d.line, d.column),
        why: why,
        fix: fix
      )
    end

    case aggregate_read(as, info) do
      {:ok, resource, rpc} ->
        {resource, rpc}

      # The aggregate action lets a client count with any filter, so it is
      # exposed on purpose (`aggregate? true`), never for the counts alone.
      {:not_aggregate, resource, action} ->
        short = Schema.short(resource)

        fail.(
          "`:pm-search-counts` counts the searches with the aggregate action of `#{action}` of #{short}, which its `expose` does not open.",
          "add `aggregate? true` to the `expose` of `#{action}` in the `pyro_maniac` section of #{inspect(resource)}: `expose :#{action} do aggregate? true end`. It lets a client count #{short} records with any filter that the read allows."
        )

      :error ->
        fail.(
          "`:pm-search-counts` counts the searches over the read that takes `{#{as}}`, and no read takes it.",
          "filter a read by it (`where {#{as}}`), and add `aggregate? true` to that read's `expose`."
        )
    end
  end

  defp search_param(%{inputs: [_ | _]}), do: "input: Record<string, string>"
  defp search_param(%{input: true}), do: "input: string"
  defp search_param(_where), do: ""

  defp entry_text(%SlotEntry{attrs: attrs}, name) do
    case Enum.find(attrs, &(&1.name == name)) do
      %Attr{value: {:string, text}} -> text
      _ -> nil
    end
  end

  # The fields of a filter that its URL names (`?f[stage]=planned`): the
  # resource's own fields that the first read that takes it filters.
  defp filter_fields(name, info) do
    case Enum.find(info.reads, fn {d, _} -> name in filter_names(d.value, info) end) do
      {%Directive{value: %Query{resolved: %{resource: resource, action: action}}}, node} ->
        expose = Schema.exposed(resource, action)

        keys = Elixir.Ash.Resource.Info.primary_key(resource)
        off = unfiltered_columns(node)

        for field <- (expose && expose.filter) || [],
            is_atom(field),
            field not in off,
            {:ok, info} <- [Schema.field(resource, [field])] do
          {field, filter_field(resource, field, info, field in keys)}
        end

      _ ->
        []
    end
  end

  # The fields of the `:pm-column` columns of a read's component with
  # `filterable={false}`.
  defp unfiltered_columns(%Component{slots: slots}) do
    for s <- slots,
        %Directive{name: :column, value: %{field: field, filterable: false}} <- s.ext,
        do: field
  end

  defp unfiltered_columns(_node), do: []

  defp filter_field(resource, field, info, key?) do
    editor = if key?, do: nil, else: editor_field(resource, field, info)

    Map.merge(
      %{client: Schema.client(resource, field), kind: kind_name(info.kind)},
      editor || %{}
    )
  end

  defp kind_name({:enum, _}), do: "enum"
  defp kind_name({:array, _}), do: "array"
  defp kind_name(kind) when is_atom(kind), do: Atom.to_string(kind)

  # What the condition editor knows of a filter field: its label, the type
  # of its value input, the options of an enum, whether it may be empty,
  # and the read of a `belongs_to` key's records. Nil for a field that the
  # editor does not offer (a list, a key without a read, another type).
  defp editor_field(resource, name, %{field: field, kind: kind}) do
    nullable = Map.get(field, :allow_nil?, true) != false
    base = %{label: PyroManiac.Info.field_label(name), nullable: nullable}

    case kind do
      :string ->
        Map.put(base, :type, "string")

      :number ->
        Map.put(base, :type, number_type(field))

      :boolean ->
        base |> Map.put(:type, "boolean") |> with_group(resource, name)

      kind when kind in [:date, :datetime, :time] ->
        Map.put(base, :type, Atom.to_string(kind))

      {:enum, values} ->
        base
        |> Map.merge(%{type: "enum", options: enum_options(field, values)})
        |> with_group(resource, name)

      :id ->
        relation_field(resource, name, base)

      _ ->
        nil
    end
  end

  defp number_type(%{type: type}) when type != nil do
    case Elixir.Ash.Type.get_type(type) do
      Elixir.Ash.Type.Integer -> "integer"
      Elixir.Ash.Type.Float -> "float"
      _ -> "decimal"
    end
  end

  defp number_type(_field), do: "decimal"

  defp enum_options(field, values) do
    case Map.get(field, :type) &&
           PyroManiac.TypeInfer.closed_values(field.type, Map.get(field, :constraints) || []) do
      [_ | _] = options ->
        Enum.map(options, &{to_string(&1.value), &1.label})

      _ ->
        Enum.map(values, &{to_string(&1), PyroManiac.Template.Ash.Boards.value_label(field, &1)})
    end
  end

  # A `belongs_to` key: labelled by its relationship ("Recipe"), its values
  # the records of the destination's read.
  defp relation_field(resource, name, base) do
    with %{name: rel} <-
           Enum.find(
             Elixir.Ash.Resource.Info.relationships(resource),
             &(&1.type == :belongs_to and &1.source_attribute == name)
           ),
         %{"rpc" => rpc, "label" => label, "search" => search} <-
           PyroManiac.Template.Ash.Actions.relation(resource, name) do
      base
      |> Map.merge(%{
        label: PyroManiac.Info.field_label(rel),
        type: "relationship",
        relation: %{rpc: rpc, label: label, search: search}
      })
      |> with_group(resource, rel)
    else
      _ -> nil
    end
  end

  # The field that counts the values of a filter field in an aggregate (the
  # editor's facet counts): an enum or a boolean attribute, or a
  # `belongs_to`.
  defp with_group(field, resource, name) do
    if PyroManiac.Aggregate.group_field(resource, name) == :error,
      do: field,
      else: Map.put(field, :group, name)
  end

  defp fields_ts(fields) do
    "{ " <>
      Enum.map_join(fields, ", ", fn {field, f} ->
        "#{Jason.encode!(Atom.to_string(field))}: { " <>
          Enum.join(
            ["client: #{Jason.encode!(f.client)}", "kind: #{Jason.encode!(f.kind)}"] ++
              editor_ts(f),
            ", "
          ) <> " }"
      end) <> " }"
  end

  defp editor_ts(%{type: type} = f) do
    ["label: pyroManiacT(#{Jason.encode!(f.label)})", "type: #{Jason.encode!(type)}"] ++
      if(f[:options],
        do: [
          "options: [" <>
            Enum.map_join(f.options, ", ", fn {value, label} ->
              "{ value: #{Jason.encode!(value)}, label: pyroManiacT(#{Jason.encode!(label)}) }"
            end) <> "]"
        ],
        else: []
      ) ++
      ["nullable: #{f.nullable}"] ++
      if(f[:relation],
        do: [
          "relation: { rpc: #{Jason.encode!(f.relation.rpc)}, label: #{Jason.encode!(f.relation.label)}, search: #{f.relation.search} }"
        ],
        else: []
      ) ++
      if(f[:group], do: ["group: #{Jason.encode!(Atom.to_string(f.group))}"], else: [])
  end

  defp editor_ts(_f), do: []

  # The `:pm-bind` names of a read's `{name}` filters: in a fragment, the names
  # that its calls pass to the arg.
  defp filter_names(%Query{where: w}, info) do
    w
    |> filter_hole_exprs()
    |> Enum.flat_map(fn
      {name, {:arg, _, arg}} -> Map.get(Map.get(info, :passed, %{}), arg, [name])
      {name, _} -> [name]
    end)
    |> Enum.uniq()
  end

  defp filter_hole_exprs(nil), do: []

  defp filter_hole_exprs({tag, cs}) when tag in [:and, :or],
    do: Enum.flat_map(cs, &filter_hole_exprs/1)

  defp filter_hole_exprs({:not, c}), do: filter_hole_exprs(c)

  defp filter_hole_exprs({:filter, %Expr{quoted: {name, _, ctx}} = e, _})
       when is_atom(name) and is_atom(ctx),
       do: [{name, e.typed}]

  defp filter_hole_exprs(_), do: []

  defp sort_referenced?(name, info) do
    Enum.any?(info.reads, fn {%Directive{value: %Query{sort: sort}}, _} ->
      Enum.any?(sort, &(as_name(sort_name(&1), info) == name))
    end)
  end

  # The `:pm-bind` name of a name in a read: in a fragment, an arg is the `:pm-bind`
  # variable that its calls pass (`<.late table={t} />`).
  defp as_name(nil, _info), do: nil

  defp as_name(name, info) do
    case {info.as[name], Map.get(Map.get(info, :passed, %{}), name)} do
      {nil, [passed]} -> passed
      _ -> name
    end
  end

  @doc "The `:pm-bind` name of a sort hole `{table.sort}` (a table) or `{s}` (a SortMenu), or nil."
  def sort_name({:hole, %Expr{typed: {:field, _, {tag, _, name}, :sort}}, _})
      when tag in [:var, :arg],
      do: name

  def sort_name({:hole, %Expr{typed: {tag, _, name}}, _})
      when tag in [:var, :arg] and is_atom(name),
      do: name

  def sort_name({:hole, %Expr{typed: nil, quoted: {{:., _, [{name, _, ctx}, :sort]}, _, []}}, _})
      when is_atom(ctx),
      do: name

  def sort_name({:hole, %Expr{typed: nil, quoted: {name, _, ctx}}, _})
      when is_atom(name) and is_atom(ctx),
      do: name

  def sort_name(_), do: nil

  # The wiring of the component -----------------------------------------------------

  @doc "Lowers `:pm-bind`: the component's declared prop and events read and set the value."
  def lower_as(%Directive{value: name}, node, ctx) do
    info = Map.get(ctx, :lists) || info(ctx)

    case Map.get(info.as, name) do
      nil -> %{node: node}
      %{kind: :filter} = a -> wire_filter(const(name), node, a, ctx)
      a -> %{node: wire(a.kind, const(name), node, a, info)}
    end
  end

  @doc """
  Lowers `:pm-bind`: the component's `list_value :selected` prop reads the
  value, and its event sets it (`selected={tab.value()}
  onSelect={tab.from("id")}`, the detail's field).
  """
  def lower_url(%Directive{value: name}, node, ctx) do
    info = Map.get(ctx, :lists) || info(ctx)

    case Map.get(info.as, name) do
      %{kind: :url, ir: ir} ->
        %{prop: prop, event: event} = Lists.lv(ir, :selected)
        c = const(name)

        field =
          case Enum.find(ir.events, &(&1.name == event)) do
            %{detail: [{key, _} | _]} -> Atom.to_string(key)
            _ -> "value"
          end

        attrs = [
          {prop, call("#{c}.value")},
          {:"on_#{event}", {:helper, :any, :"#{c}.from", [{:lit, :string, field}]}}
        ]

        node = put_attrs(node, Enum.map(attrs, fn {k, t} -> attr(k, t, node) end))
        %{node: %{node | children: Enum.map(node.children, &choice_command(&1, c))}}

      _ ->
        %{node: node}
    end
  end

  # The values of the children (the tabs) that have a `value`, in order.
  defp choice_values(node) do
    for %Component{} = child <- node.children, value = choice_value(child), do: value
  end

  defp choice_value(%Component{attrs: attrs}) do
    Enum.find_value(attrs, fn
      %Attr{name: "value", value: {:string, text}} -> text
      _ -> nil
    end)
  end

  # A child with a `value` carries the command Next view or Previous view
  # when it is the one after or before the chosen value
  # (`data-shortcut={tab.shortcut("two").id}`, none on the others).
  defp choice_command(%Component{} = child, c) do
    case choice_value(child) do
      nil ->
        child

      value ->
        shortcut = {:helper, :any, :"#{c}.shortcut", [{:lit, :string, value}]}
        put_attrs(child, command_attrs(shortcut, child))
    end
  end

  defp choice_command(child, _c), do: child

  # The attributes of a built-in command, as `:shortcut` lowers them, from
  # its runtime value (`tab.shortcut("two")`: `id`, `keys`, `aria`, `label`).
  defp command_attrs(shortcut, node) do
    for {name, key} <- [
          {:"data-shortcut", :id},
          {:"data-shortcut-keys", :keys},
          {:"aria-keyshortcuts", :aria},
          {:"data-shortcut-label", :label}
        ],
        not Enum.any?(node.attrs, &(&1.name == Atom.to_string(name))) do
      attr(name, {:field, :string, shortcut, key}, node)
    end
  end

  defp call(fun, args \\ [], type \\ :string), do: {:helper, type, String.to_atom(fun), args}
  defp on(c, key), do: {:field, :string, call("#{c}.on"), key}

  defp attr(name, typed, node),
    do: %Attr{
      name: Atom.to_string(name),
      value: %Expr{typed: typed, source: "", line: node.line, column: node.column},
      line: node.line,
      column: node.column
    }

  defp put_attrs(node, attrs) do
    names = Enum.map(attrs, & &1.name)
    %{node | attrs: Enum.reject(node.attrs, &(&1.name in names)) ++ attrs}
  end

  defp prop?(ir, name), do: Enum.any?(ir.props, &(&1.name == name))
  defp event?(ir, name), do: Enum.any?(ir.events, &(&1.name == name))

  defp handlers(ir, c, pairs) do
    for {event, key} <- pairs, event != nil, event?(ir, event) do
      {:"on_#{event}", on(c, key)}
    end
  end

  # A filter: the value and its events; a chip (the family's member with a
  # `value` and a `label`) for each condition and group at the top of the
  # filter; when the component sends `add` and `chip_edit` and has an
  # `editor` slot, the condition editor in that slot; and with `:pm-saved-filters`,
  # the presets of a component with `list_value :presets` (PresetMenu) in
  # its slots.
  defp wire_filter(c, node, a, ctx) do
    lv = Lists.lv(a.ir, :filter)
    editor? = editor?(a.ir)
    edits = if editor?, do: [{:add, :add}, {:chip_edit, :chip_edit}], else: []

    attrs =
      [{lv.prop, call("#{c}.value", [], :map)}] ++
        handlers(a.ir, c, [{lv.event, :change}] ++ chip_remove(lv) ++ edits)

    node = put_attrs(node, Enum.map(attrs, fn {k, t} -> attr(k, t, node) end))

    node =
      if Enum.any?(node.ext, &(&1.name == :"saved-filters")),
        do: wire_presets(c, node),
        else: node

    {node, chip_imports} =
      case chip_member(a.ir) do
        nil ->
          {node, []}

        member ->
          {%{node | children: node.children ++ [chips(c, member, node)]}, import_of(member, ctx)}
      end

    if editor? do
      editor = %Element{
        tag: "PyroManiacFilterEditor",
        attrs: [attr(:editor, call("#{c}.editor", [], :any), node)],
        line: node.line,
        column: node.column,
        self_closing: true
      }

      %{
        node: put_slot(node, :editor, editor),
        imports: chip_imports ++ [~s(import { PyroManiacFilterEditor } from "#{package()}";)]
      }
    else
      %{node: node, imports: chip_imports}
    end
  end

  # A component with `list_value :presets` (PresetMenu) in a slot of the
  # bar: its presets, the active one, and its events, from `f.presets`.
  defp wire_presets(c, node) do
    slots =
      Enum.map(node.slots, fn %SlotEntry{} = s ->
        %{s | children: Enum.map(s.children, &preset_menu(c, &1))}
      end)

    %{node | slots: slots}
  end

  defp preset_menu(c, %Component{module: m} = child) do
    with ir when ir != nil <- ir(m),
         %{prop: prop} = lv <- Lists.lv(ir, :presets) do
      p = "#{c}.presets"

      attrs =
        [{prop, call("#{p}.items", [], {:list, :map})}] ++
          for(
            {name, fun, type} <- [
              {:active, "active", {:optional, :string}},
              {:changed, "changed", :boolean},
              {:can_share, "canShare", :boolean}
            ],
            prop?(ir, name),
            do: {name, call("#{p}.#{fun}", [], type)}
          ) ++
          for event <- [lv.event | lv.events], event != nil, event?(ir, event) do
            {:"on_#{event}", {:field, :string, call("#{p}.on"), event}}
          end

      put_attrs(child, Enum.map(attrs, fn {k, t} -> attr(k, t, child) end))
    else
      _ -> child
    end
  end

  defp preset_menu(_c, child), do: child

  @chip_type {:map,
              [
                id: :string,
                label: :string,
                editable: :boolean,
                group: :boolean,
                error: {:optional, :string}
              ]}

  # `<FilterChip :for={chip <- f.chips()} value={chip.id} label={chip.label} ... />`,
  # keyed by the chip's id, so the chip that opened the editor stays.
  defp chips(c, member, node) do
    chip = {:param, @chip_type, :pyro_chip}
    mir = Pyro.Component.Info.ir(member)
    field = fn key, type -> {:field, type, chip, key} end

    attrs =
      for {prop, key, type} <- [
            {:value, :id, :string},
            {:label, :label, :string},
            {:editable, :editable, :boolean},
            {:group, :group, :boolean},
            {:error, :error, {:optional, :string}}
          ],
          Enum.any?(mir.props, &(&1.name == prop)),
          do: attr(prop, field.(key, type), node)

    %Pyro.Template.For{
      var: :pyro_chip,
      list: call("#{c}.chips", [], {:list, @chip_type}),
      key: %Expr{typed: field.(:id, :string), source: "", line: node.line, column: node.column},
      body: %Component{
        module: member,
        name: inspect(member) |> String.split(".") |> List.last(),
        attrs: attrs,
        line: node.line,
        column: node.column
      },
      line: node.line,
      column: node.column
    }
  end

  # The import of a library component that the lowering adds (an app's
  # component imports the ones of its template only).
  defp import_of(module, ctx) do
    app = ctx[:component] && Map.get(ctx.component, :app)
    package = app && Pyro.App.package(app, module, :solid)
    name = Pyro.Component.Info.ir(module).name |> Pyro.IR.Names.pascal()
    if package, do: [~s(import { #{name} } from "#{package}";)], else: []
  end

  defp put_slot(node, slot, element) do
    case Enum.find_index(node.slots, &(&1.name == slot)) do
      nil ->
        entry = %SlotEntry{
          name: slot,
          children: [element],
          line: node.line,
          column: node.column
        }

        %{node | slots: node.slots ++ [entry]}

      i ->
        %{
          node
          | slots: List.update_at(node.slots, i, &%{&1 | children: &1.children ++ [element]})
        }
    end
  end

  # The member of the component's family with a `value` and a `label` (FilterBar's FilterChip).
  defp chip_member(ir) do
    Enum.find_value(ir.slots, fn slot ->
      with m when m != nil <- slot.member,
           true <- Pyro.Component.component?(m),
           %{props: props} <- Pyro.Component.Info.ir(m),
           true <- chip_props?(props),
           do: m,
           else: (_ -> nil)
    end)
  end

  defp chip_props?(props) do
    names = Enum.map(props, & &1.name)
    :value in names and :label in names
  end

  # The condition editor goes into the `editor` slot of a component that
  # sends `add` and `chip_edit`.
  defp editor?(ir) do
    event?(ir, :add) and event?(ir, :chip_edit) and
      Enum.any?(ir.slots, &(&1.name == :editor and &1.entry == nil and &1.member == nil))
  end

  defp wire(:page, c, node, a, info) do
    lv = Lists.lv(a.ir, :page)
    page = {:field, :map, call("#{c}.value", [], :map), :page}
    size = {:field, :map, call("#{c}.value", [], :map), :size}

    written = Enum.map(node.attrs, & &1.name)

    attrs =
      [{lv.prop, page}] ++
        if(lv.size, do: [{lv.size, size}], else: []) ++
        if(lv.total && Atom.to_string(lv.total) not in written,
          do: [{lv.total, call("#{c}.pageCount")}],
          else: []
        ) ++
        if(
          prop?(a.ir, :page_href) and "page_href" not in written and
            not keyset_pager?(a.directive.value, info),
          do: [{:page_href, call("#{c}.href")}],
          else: []
        ) ++
        for(
          {prop, fun} <- [has_previous: "hasPrevious", has_next: "hasNext"],
          prop?(a.ir, prop) and Atom.to_string(prop) not in written,
          do: {prop, call("#{c}.#{fun}", [], :boolean)}
        ) ++
        handlers(a.ir, c, [{lv.event, :page}] ++ Enum.map(lv.events, &{&1, page_event(&1, lv)}))

    put_attrs(node, Enum.map(attrs, fn {k, t} -> attr(k, t, node) end))
  end

  defp wire(:sort, c, node, a, _info) do
    lv = Lists.lv(a.ir, :sort)

    fields =
      for col <- a.ir.collections,
          do: {col.name, call("#{c}.fields", [], {:list, :map})}

    attrs =
      [{lv.prop, call("#{c}.items", [], {:list, :map})}] ++
        fields ++ handlers(a.ir, c, [{lv.event, :change}])

    put_attrs(node, Enum.map(attrs, fn {k, t} -> attr(k, t, node) end))
  end

  defp wire(:table, c, node, a, info) do
    sort = Lists.lv(a.ir, :sort)
    selection = Lists.lv(a.ir, :selection)
    select? = Enum.any?(node.ext, &(&1.name == :selectable))
    sorted? = sort != nil and sort_referenced?(a.directive.value, info)

    attrs =
      column_attrs(a.ir, c) ++
        if(sorted?, do: handlers(a.ir, c, [{sort.event, :sort}]), else: []) ++
        if(select? and selection,
          do:
            handlers(
              a.ir,
              c,
              [{selection.event, :toggle}] ++
                Enum.map(selection.events, &{&1, selection_event(&1)})
            ) ++
              selection_props(a.ir, c),
          else: []
        )

    node = put_attrs(node, Enum.map(attrs, fn {k, t} -> attr(k, t, node) end))
    if sorted?, do: sort_entries(node, c, sort, a.ir), else: node
  end

  # The hidden columns and the user's order of the columns, with the events
  # that change them.
  defp column_attrs(ir, c) do
    case {Lists.lv(ir, :columns), Lists.lv(ir, :column_order)} do
      {nil, _} ->
        []

      {columns, order} ->
        if(columns.prop,
          do: [{columns.prop, call("#{c}.hidden", [], {:list, :string})}],
          else: []
        ) ++
          handlers(ir, c, [{columns.event, :columns}]) ++
          if(order && order.prop,
            do:
              [{order.prop, call("#{c}.order", [], {:list, :string})}] ++
                handlers(ir, c, [{order.event, :order}]),
            else: []
          )
    end
  end

  defp chip_remove(lv),
    do: if(:chip_remove in lv.events, do: [{:chip_remove, :chip_remove}], else: [])

  defp page_event(:page_size, _lv), do: :size
  defp page_event(event, _lv), do: event

  defp selection_event(:selection_toggle_all), do: :toggle_all
  defp selection_event(:select_all_matching), do: :all_matching
  defp selection_event(event), do: event

  defp selection_props(ir, c) do
    for {prop, typed} <- [
          all_matching:
            {:field, :boolean, {:field, :map, call("#{c}.value", [], :map), :selection}, :all},
          more_matching: call("#{c}.moreMatching", [], :boolean),
          matching_count: call("#{c}.matchingCount", [], :integer)
        ],
        prop?(ir, prop),
        do: {prop, typed}
  end

  @doc """
  The rows of a DataTable with `:pm-bind` and `:pm-selectable`, with their `selected`
  field: the read lowers this, once it took the fields that the rows need
  from the plain `rows={...}`.
  """
  def selected_rows(%Component{} = node, ctx) do
    info = lists(ctx)

    with name when not is_nil(name) <- selected_table(node, info),
         %{} = selection <- Lists.lv(info.as[name].ir, :selection) do
      select_rows(node, const(name), selection)
    else
      _ -> node
    end
  end

  # The rows with their `selected` field.
  defp select_rows(node, c, %{prop: prop}) when not is_nil(prop) do
    name = Atom.to_string(prop)

    attrs =
      Enum.map(node.attrs, fn
        %Attr{name: ^name, value: %Expr{typed: typed} = e} = a when typed != nil ->
          %{a | value: %{e | typed: call("#{c}.rows", [typed], {:list, :map})}}

        a ->
          a
      end)

    %{node | attrs: attrs}
  end

  defp select_rows(node, _c, _selection), do: node

  # The sorted entries: `sortable` and the fields of the sort.
  defp sort_entries(node, c, %{slot: slot, fields: fields}, ir) do
    entry = (Enum.find(ir.slots, &(&1.name == slot)) || %{entry: []}).entry || []

    slots =
      Enum.map(node.slots, fn
        %SlotEntry{name: ^slot} = s ->
          case Enum.find(s.ext, &match?(%Directive{name: :column, value: %{sortable: true}}, &1)) do
            nil -> s
            %Directive{value: f} -> sort_entry(s, f, c, entry, fields)
          end

        s ->
          s
      end)

    %{node | slots: slots}
  end

  defp sort_entry(s, f, c, entry, fields) do
    id = entry_text(s, "id") || Atom.to_string(f.field)
    col = call("#{c}.col", [{:lit, :string, id}], :map)

    extra =
      if(Keyword.has_key?(entry, :sortable),
        do: [{:sortable, {:lit, :boolean, true}}],
        else: []
      ) ++
        for(field <- fields, do: {field, {:field, :string, col, field}})

    put_attrs(s, Enum.map(extra, fn {k, t} -> attr(k, t, s) end))
  end

  # `:pm-column` cells ----------------------------------------------------------------

  @doc """
  Lowers `:pm-column`: an entry without content shows the field's value,
  formatted by its type. With a library component of the app for it, a
  date-time is a `Time` (`display: :date`), and the files of an attachment
  (AshStorage `has_many_attached`) are `AttachmentBadge`s.
  """
  def lower_field(%Directive{value: %{field: field} = f}, %SlotEntry{} = s, ctx) do
    if content?(s), do: %{node: s}, else: field_cell(f, field, s, ctx)
  end

  def lower_field(_d, node, _ctx), do: %{node: node}

  @row {:param, :map, :pyro_row}

  defp field_cell(%{kind: :attachments}, field, s, ctx) do
    file = {:param, :map, :pyro_file}
    blob = {:field, :map, file, :blob}

    {body, imports} =
      case library_component(ctx, "AttachmentBadge") do
        nil ->
          {%Expr{
             typed: {:field, :string, blob, :filename},
             source: "",
             line: s.line,
             column: s.column
           }, []}

        badge ->
          attrs =
            for {prop, typed} <- [
                  name: {:field, :string, blob, :filename},
                  size: {:field, :integer, blob, :byte_size},
                  content_type: {:field, :string, blob, :content_type},
                  url: {:field, :string, file, :url}
                ],
                prop?(ir(badge), prop),
                do: attr(prop, typed, s)

          {library_node(badge, attrs, s), import_of(badge, ctx)}
      end

    files = %Pyro.Template.For{
      var: :pyro_file,
      list: {:field, {:list, :map}, @row, field},
      key: %Expr{typed: {:field, :string, file, :id}, source: "", line: s.line, column: s.column},
      body: body,
      line: s.line,
      column: s.column
    }

    %{node: %{s | let: :pyro_row, children: [files]}, imports: imports}
  end

  defp field_cell(%{kind: :datetime} = f, field, s, ctx) do
    case library_component(ctx, "Time") do
      nil ->
        presented_cell(f, field, s)

      time ->
        value = {:field, :string, @row, field}

        attrs =
          [attr(:value, value, s)] ++
            if prop?(ir(time), :display),
              do: [attr(:display, {:lit, {:enum, [:date]}, :date}, s)],
              else: []

        cell = %If{
          condition: %Expr{typed: value, source: "", line: s.line, column: s.column},
          then: library_node(time, attrs, s)
        }

        %{node: %{s | let: :pyro_row, children: [cell]}, imports: import_of(time, ctx)}
    end
  end

  defp field_cell(f, field, s, _ctx), do: presented_cell(f, field, s)

  defp presented_cell(f, field, s) do
    value = {:field, :string, @row, field}

    opts =
      case {f.kind, PyroManiac.Localize.present_options(f[:meaning])} do
        {:relationship, _} -> [label_key: {:lit, :string, "label"}]
        {kind, nil} -> [type: {:lit, :string, format_type(kind, f[:type])}]
        {_kind, meaning} -> present_opts(meaning)
      end

    number =
      for {key, n} <- Enum.sort(Map.get(f, :number) || %{}), do: {key, {:lit, :integer, n}}

    cell = call("pyroPresenter.present", [value, {:map_lit, :map, opts ++ number}])
    expr = %Expr{typed: cell, source: "", line: s.line, column: s.column}
    %{node: %{s | let: :pyro_row, children: [expr]}}
  end

  # A component of the app's libraries by its name (`"Time"`), or nil (a
  # template outside an app).
  defp library_component(ctx, name) do
    app = ctx[:component] && Map.get(ctx.component, :app)

    if app do
      Enum.find_value(Pyro.App.config(app).libraries, fn lib ->
        Enum.find(Pyro.Library.Info.components(lib), &(Names.pascal(ir(&1).name) == name))
      end)
    end
  end

  defp library_node(module, attrs, s) do
    %Component{
      module: module,
      name: Names.pascal(ir(module).name),
      attrs: attrs,
      line: s.line,
      column: s.column
    }
  end

  # A `:let` alone is not content: `<:col :pm-column={:in} :let={r}
  # :pm-inline-edit={update(r)} />` names the row for its directives and
  # shows the field.
  defp content?(%SlotEntry{children: children}),
    do:
      not Enum.all?(children, &match?(%Pyro.Template.Text{text: t} when is_binary(t), &1)) or
        not Enum.all?(children, &(String.trim(&1.text) == ""))

  # A meaning (ash_localize) as the presenter's options: `type: "unit", unit: "liter"`.
  defp present_opts(meaning) do
    for {key, value} <- Enum.sort(meaning), value != nil do
      lit =
        cond do
          is_integer(value) -> {:lit, :integer, value}
          is_float(value) -> {:lit, :float, value}
          true -> {:lit, :string, to_string(value)}
        end

      {String.to_atom(key), lit}
    end
  end

  defp format_type({:enum, _}, _), do: "enum"

  defp format_type(:number, type) when type in [:integer, :float, :decimal],
    do: Atom.to_string(type)

  defp format_type(:number, _), do: "decimal"
  defp format_type(:id, _), do: "string"

  defp format_type(kind, _) when kind in [:string, :boolean, :date, :datetime, :time],
    do: Atom.to_string(kind)

  defp format_type(_, _), do: "string"

  @doc """
  The paths that the `:pm-column` columns of a component read of its rows:
  the field, a relationship's label, or the files of an attachment.
  """
  def field_paths(%Component{slots: slots}) do
    for s <- slots,
        %Directive{name: :column, value: %{field: field} = f} <- s.ext,
        not content?(s) or f.kind not in [:relationship, :attachments],
        path <- field_paths(f.kind, field),
        do: path
  end

  defp field_paths(:relationship, field), do: [[field, :label]]

  defp field_paths(:attachments, field),
    do: [
      [field, :id],
      [field, :url],
      [field, :blob, :filename],
      [field, :blob, :byte_size],
      [field, :blob, :content_type]
    ]

  defp field_paths(_kind, field), do: [[field]]

  # Reads -------------------------------------------------------------------------

  @doc "The TypeScript of a `{name}` filter in a read's `where`, or nil when it is no list value."
  def filter_ts(%Expr{typed: {:var, _, name}}, ctx) do
    case lists(ctx).as[name] do
      %{kind: :filter} -> "#{const(name)}.filter()"
      _ -> nil
    end
  end

  # A fragment's arg `{:filter, R}`: the filter that its calls pass.
  def filter_ts(%Expr{typed: {:arg, _, name}}, ctx) do
    passed =
      for %Pyro.Template.FragmentCall{attrs: attrs} <- fragment_calls(ctx),
          %Attr{name: attr, value: %Expr{typed: typed}} <- attrs,
          attr == Atom.to_string(name),
          uniq: true,
          do: typed

    case passed do
      [{:var, _, _} = var] -> filter_ts(%Expr{typed: var}, ctx)
      _ -> nil
    end
  end

  def filter_ts(_e, _ctx), do: nil

  defp fragment_calls(ctx) do
    nodes =
      ctx.component.template ++
        Enum.flat_map(Map.values(ctx.component.fragments || %{}), & &1.nodes)

    Pyro.Template.reduce(nodes, [], fn
      %Pyro.Template.FragmentCall{} = call, acc -> [call | acc]
      _, acc -> acc
    end)
  end

  @doc "The TypeScript of a `{table.sort}` or `{s}` (a SortMenu) sort hole, or nil."
  def sort_ts(item, ctx) do
    info = lists(ctx)

    with name when not is_nil(name) <- as_name(sort_name(item), info),
         %{kind: kind} when kind in [:table, :sort] <- info.as[name] do
      "#{const(name)}.sortInput()"
    else
      _ -> nil
    end
  end

  defp lists(ctx), do: Map.get(ctx, :lists) || info(ctx)

  @doc """
  The line after a read that follows its list values: `followRead(read, {
  page, resets, selection })`, or none.
  """
  def follow_lines(%Directive{value: %Query{} = q}, node, name, ctx) do
    info = lists(ctx)
    page = page_of(q, info)
    resets = resets_of(q, info)
    selection = selected_table(node, info)

    options =
      if(page, do: ["page: #{const(page)}"], else: []) ++
        if(resets != [], do: ["resets: [#{Enum.join(Enum.uniq(resets), ", ")}]"], else: []) ++
        if(selection, do: ["selection: #{const(selection)}"], else: [])

    if options == [],
      do: {[], []},
      else: {["pyroFollowRead(#{name}, { #{Enum.join(options, ", ")} });"], ["followRead"]}
  end

  # The pager of a read that pages by keyset only (no offset pagination): it
  # turns to the page before or after, by the read's keysets.
  defp keyset_pager?(name, info) do
    Enum.any?(info.reads, fn
      {%Directive{value: %Query{resolved: %{pagination: %{offset?: false}}} = q}, _} ->
        page_of(q, info) == name

      _ ->
        false
    end)
  end

  defp page_of(q, info) do
    case q.page do
      {:hole, %Expr{typed: {tag, _, p}}, _} when tag in [:var, :arg] ->
        p = as_name(p, info)
        if match?(%{kind: :page}, info.as[p]), do: p

      _ ->
        nil
    end
  end

  @doc "The TypeScript of a `page {pager}` hole that is a Pagination's value (also a fragment's arg), or nil."
  def page_ts(%Expr{typed: {tag, _, _}} = e, ctx) when tag in [:var, :arg] do
    case page_of(%{page: {:hole, e, nil}}, lists(ctx)) do
      nil -> nil
      name -> "#{const(name)}.value()"
    end
  end

  def page_ts(_e, _ctx), do: nil

  # The values whose change sends the pager back to page 1: the filters and
  # the table sorts of the read.
  defp resets_of(q, info) do
    filters =
      for n <- filter_names(q, info),
          match?(%{kind: :filter}, info.as[n]),
          do: const(n)

    sorts =
      for item <- q.sort,
          n = as_name(sort_name(item), info),
          kind = info.as[n] && info.as[n].kind,
          kind in [:table, :sort],
          do: if(kind == :table, do: "#{const(n)}.sort", else: const(n))

    filters ++ sorts
  end

  # The `:pm-bind` name of a DataTable with `:pm-selectable`, or nil.
  defp selected_table(%Component{ext: ext}, info) do
    with %Directive{value: n} <- Enum.find(ext, &(&1.name == :bind)),
         true <- Enum.any?(ext, &(&1.name == :selectable)),
         %{kind: :table} <- info.as[n] do
      n
    else
      _ -> nil
    end
  end

  defp selected_table(_node, _info), do: nil
end
