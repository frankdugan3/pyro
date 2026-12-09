defmodule PyroManiac.Template.Ash.Lists do
  @moduledoc """
  The list values of the Ash directives (`PyroManiac.Template.Ash`): what
  `:pm-bind` binds, and the directives that go with it.

  `:pm-bind="name"` on a component that declares `list_value`s
  (`Pyro.Component.Info.list_values/1`) binds `name` in the whole
  template to them, by what the component declares:

    * a `:filter` (a FilterBar): `name` is the filter, the component's
      value (`%{conditions, searches}`); a read takes it in `where
      {name}`, which tells the filter its resource;
    * a `:page` (a Pagination): `name` is `%{page, size, total}`; a read
      takes it in `page {name}`, and fills its total;
    * a `:sort` in a prop (a SortMenu): `name` is the sort text
      (`"-brew_date,batch_number"`); a read takes it in `sort {name}`,
      which gives the menu its fields (the read's `expose` sort, with
      their labels);
    * a `:sort`, `:columns` and `:selection` of a slot of entries (a
      DataTable): `name.sort` (a sort text, `sort {name.sort}`),
      `name.columns` (the hidden columns), with `:pm-selectable`,
      `name.selection` (`%{ids, all, count}`), and with an `<:expansion>`,
      `name.open` (the ids of the open rows, `table[open]=b1,b2`).

  Each value is kept under its own key in the URL (`?f[stage]=planned`,
  `pager=2`, `table[sort]=-brew_date`); the hidden columns and the saved
  filters are stored in the browser, under the component's module and the
  `:pm-bind` name.

  The other directives:

    * `<:search name="..." label="..." :pm-where="contains(batch_number,
      {input})" />`, an entry of a FilterBar with `:pm-bind`: a search, typed
      against the resource of the reads that take the filter; `{input}` is
      the text that the user types (no `{input}`: a toggle);
    * `:pm-field={:name}` on an entry of a DataTable with `:pm-read`: a column of
      the field, with its id, its label and its value (when the entry has
      no content), sortable where the read's `expose` sorts it;
    * `:pm-visibility="always|default|optional"` on an entry of a DataTable with
      `:pm-bind`: whether the user can hide the column;
    * `:pm-selectable` on a DataTable with `:pm-bind`: the selection;
    * `:pm-saved-filters="client"` on a FilterBar with `:pm-bind`: saved filters.
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, SlotEntry, Types}
  alias PyroManiac.Template.Ash.{Check, Query, Schema}

  @marker :__resource__
  @reads :__reads__

  @doc "The type of a selection: the selected ids, or all matching records (`all`), and their count."
  def selection_type,
    do: {:map, [ids: {:list, :string}, all: :boolean, count: :integer]}

  @doc "The type of a page: the page (from 1), its size and the total of records."
  def page_type, do: {:map, [page: :integer, size: :integer, total: {:optional, :integer}]}

  # Kinds -------------------------------------------------------------------------

  @doc """
  What `:pm-bind` binds on a component of IR `ir`: `:filter`, `:page`, `:table`,
  or nil when it declares no list value that `:pm-bind` binds.
  """
  def kind(nil), do: nil

  def kind(ir), do: Enum.find([:filter, :page, :table, :sort], &binds?(ir, &1))

  defp binds?(ir, :table),
    do: Enum.any?(ir.list_values, &(&1.name == :columns or (&1.name == :sort and &1.slot != nil)))

  defp binds?(ir, name), do: match?(%{prop: prop} when prop != nil, lv(ir, name))

  @doc "The list value `name` of a component's IR, or nil."
  def lv(ir, name), do: Enum.find(ir.list_values, &(&1.name == name))

  defp short(module), do: module |> inspect() |> String.split(".") |> List.last()

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  # The binding -------------------------------------------------------------------

  @doc """
  The template-wide bindings of the `:pm-bind` and `:pm-bind` directives
  (`prepare`): `{:ok, %{name => type}}` or `{:error, errors}`. A filter's
  type names the resource of the reads that take it, and their actions; a
  `:pm-bind` value is a string.
  """
  def bindings(pairs, env) do
    reads =
      filter_reads(Enum.map(pairs, &{elem(&1, 0), %{}}) ++ fragment_directives(env))

    {bindings, errors} =
      for {%Directive{name: :bind, value: name} = d, node} <- pairs,
          kind = bind_kind(node, env),
          is_atom(name),
          reduce: {%{}, []} do
        {acc, errors} ->
          if Map.has_key?(acc, name) do
            {acc,
             errors ++
               [
                 err(
                   d,
                   "`:pm-bind=\"#{name}\"` takes a name that another `:pm-bind` of this template takes; give each its own name."
                 )
               ]}
          else
            {put_binding(acc, name, binding_of(kind, node, env, Map.get(reads, name, []))),
             errors}
          end
      end

    if errors == [], do: {:ok, bindings}, else: {:error, errors}
  end

  defp put_binding(acc, _name, nil), do: acc
  defp put_binding(acc, name, type), do: Map.put(acc, name, type)

  defp binding(%Component{module: module} = node, env, reads) do
    ir = env[:component] && env.component.(module)

    case kind(ir) do
      :filter -> filter_type(ir, reads)
      :page -> page_type()
      :table -> table_type(ir, node)
      :sort -> {:optional, :string}
      nil -> nil
    end
  end

  defp binding(_node, _env, _reads), do: nil

  defp binding_of(:value, node, env, _reads), do: url_binding(node, env)
  defp binding_of(:list, node, env, reads), do: binding(node, env, reads)
  defp binding_of(nil, _node, _env, _reads), do: nil

  @doc """
  What `:pm-bind` binds on a component (its IR, or the node, whose IR is
  read from the compiled component): `:list` for its list values (a
  filter, a page, a sort, a table's sort and columns), `:value` for its
  controlled value (`list_value :selected`, a tab), or nil.
  """
  def bind_kind(%Component{module: module}), do: bind_kind(component_ir(module))
  def bind_kind(%{list_values: _} = ir), do: if(kind(ir), do: :list, else: value_kind(ir))
  def bind_kind(_), do: nil

  @doc "As `bind_kind/1`, with the IR from the check's env."
  def bind_kind(%Component{module: module}, env),
    do: bind_kind(env[:component] && env.component.(module))

  def bind_kind(_node, _env), do: nil

  defp value_kind(ir) do
    case lv(ir, :selected) do
      %{prop: prop, event: event} when not is_nil(prop) and not is_nil(event) -> :value
      _ -> nil
    end
  end

  @doc """
  Checks `:pm-bind`: the list values of a component (`check_as/3`), or its
  controlled value (`check_url/3`).
  """
  def check_bind(%Directive{} = d, %Component{module: module} = node, env) do
    case bind_kind(node, env) do
      :list ->
        check_as(d, node, env)

      :value ->
        check_url(d, node, env)

      nil ->
        {:error,
         [
           err(
             d,
             "#{short(module)} has nothing that `:pm-bind` binds: list values (a filter, a page, a sort, a table's sort and columns) or a controlled value (`list_value :selected`, the tab of Tabs)."
           )
         ]}
    end
  end

  def check_bind(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-bind` binds the values of a component: `<FilterBar :pm-bind=\"f\">`, `<Tabs label=\"Views\" :pm-bind=\"view\">`."
         )
       ]}

  defp url_binding(%Component{module: module}, env) do
    ir = env[:component] && env.component.(module)
    if ir && lv(ir, :selected), do: :string
  end

  defp url_binding(_node, _env), do: nil

  defp filter_type(ir, reads) do
    %{prop: prop} = lv(ir, :filter)

    fields =
      case Enum.find(ir.props, &(&1.name == prop)) do
        %{type: type} ->
          case Types.base(type) do
            {:map, fields} -> fields
            _ -> []
          end

        nil ->
          []
      end

    case Enum.uniq_by(reads, &elem(&1, 0)) do
      [] ->
        {:map, fields}

      # A read of another resource gets the error when it is checked: `{f}`
      # filters the resource of the first read.
      [{resource, _, _} | _] ->
        actions = for {^resource, action, _} <- reads, uniq: true, do: action

        {:map, fields ++ [{@marker, {:enum, [resource]}}, {@reads, {:enum, actions}}]}
    end
  end

  defp table_type(ir, node) do
    select? = Enum.any?(node.ext, &(&1.name == :selectable))

    fields =
      for lv <- ir.list_values,
          lv.name in [:sort, :columns, :selection],
          lv.name != :selection or select?,
          do:
            {lv.name,
             case lv.name do
               :sort -> {:optional, :string}
               :columns -> {:list, :string}
               :selection -> selection_type()
             end}

    open = if expands?(node, ir), do: [open: {:list, :string}], else: []

    {:map, fields ++ open ++ read_markers(node)}
  end

  @doc """
  Whether a component's node opens rows into their details: an
  `<:expansion>` entry, and an `expand` event (a DataTable's).
  """
  def expands?(%Component{slots: slots}, %{events: events}),
    do:
      Enum.any?(slots, &(&1.name == :expansion)) and
        Enum.any?(events, &(&1.name == :expand))

  def expands?(_node, _ir), do: false

  @doc """
  Checks the row expansions of a component that a read fills: its open
  rows are a value of its `:pm-bind` (`table.open`, `?table[open]=b1,b2` in the
  URL), so a reload or a shared link opens them again.
  """
  def check_expansion(%Directive{} = d, %Component{module: module} = node, env) do
    ir = env[:component] && env.component.(module)

    if expands?(node, ir) and not Enum.any?(node.ext, &(&1.name == :bind)) do
      {:error,
       [
         err(
           d,
           "#{short(module)} opens rows into their `<:expansion>`; its `:pm-bind` keeps the open rows in the URL (`?table[open]=...`). Add `:pm-bind=\"table\"`."
         )
       ]}
    else
      :ok
    end
  end

  # The resource and the action of a table's read, for `bulk(action,
  # table.selection)`.
  defp read_markers(%{ext: ext}) do
    with %Directive{value: %Query{source: %{type: :action} = s}} <-
           Enum.find(ext, &(&1.name == :read)),
         {:ok, resource} <- Schema.resource(s.module, s.alias) do
      [{@marker, {:enum, [resource]}}, {@reads, {:enum, [s.action]}}]
    else
      _ -> []
    end
  end

  # `%{name => [{resource, action, pos}]}`: the reads of a resource's action
  # that take `{name}` in their `where`. A read in a fragment takes the
  # name of its arg, which `renames` gives as the names that its calls pass.
  defp filter_reads(directives) do
    for {%Directive{name: :read, value: %Query{source: %{type: :action} = s, where: w}}, renames} <-
          directives,
        {hole, pos} <- filter_holes(w),
        name <- Map.get(renames, hole, [hole]),
        {:ok, resource} <- [Schema.resource(s.module, s.alias)],
        action = s.action,
        reduce: %{} do
      acc -> Map.update(acc, name, [{resource, action, pos}], &(&1 ++ [{resource, action, pos}]))
    end
  end

  @doc """
  The `:pm-bind` names of a compiled component (its IR), which a link's `with`
  sets: `%{name => {kind, reads}}`, `kind` what `:pm-bind` binds (`kind/1`) and
  `reads` the `{resource, action}` of the reads that take a filter.
  """
  def as_names(%{template: template, fragments: fragments}) do
    fragment_nodes = for {name, f} <- fragments || %{}, into: %{}, do: {name, f.nodes}
    env = %{fragments: fragment_nodes, nodes: template}
    all = template ++ Enum.flat_map(Map.values(fragment_nodes), & &1)

    reads =
      filter_reads(
        Enum.map(Extension.occurrences(template), &{elem(&1, 0), %{}}) ++
          fragment_directives(env)
      )

    for {%Directive{name: :bind, value: name}, %Component{module: module}} <-
          Extension.occurrences(all),
        is_atom(name),
        kind(component_ir(module)) != nil,
        into: %{},
        do:
          {name,
           {kind(component_ir(module)),
            for(
              {resource, action, _} <- Map.get(reads, name, []),
              uniq: true,
              do: {resource, action}
            )}}
  end

  defp component_ir(module) do
    Pyro.Component.Info.ir(module)
  rescue
    _ -> nil
  end

  # The directives of the template's fragments: a read in a fragment that
  # takes `{f}` (an arg `f: {:filter, R}`) tells the FilterBar whose `:pm-bind`
  # variable the calls pass (`<.late f={g} />`, `:pm-bind="g"`) its resource,
  # as a read of the template does; without a call, the FilterBar `:pm-bind="f"`.
  defp fragment_directives(env) do
    fragments = Map.get(env, :fragments) || %{}

    passed =
      fragment_args(
        Map.get(env, :nodes, []) ++ Enum.flat_map(Map.values(fragments), &List.wrap/1)
      )

    for {name, nodes} <- fragments,
        is_list(nodes),
        {%Directive{extension: PyroManiac.Template.Ash} = d, _node} <-
          Extension.occurrences(nodes),
        do: {d, Map.get(passed, name, %{})}
  end

  defp add_fragment_arg(acc, fragment, arg, var) do
    Map.update(acc, fragment, %{arg => [var]}, fn args ->
      Map.update(args, arg, [var], &Enum.uniq(&1 ++ [var]))
    end)
  end

  # `%{fragment => %{arg => [name]}}`: the variables that the calls of each
  # fragment pass to its args (`<.late f={g} />`).
  defp fragment_args(nodes) do
    Pyro.Template.reduce(nodes, %{}, fn
      %Pyro.Template.FragmentCall{name: fragment, attrs: attrs}, acc ->
        for %Attr{name: arg, value: %Expr{quoted: {var, _, ctx}}} <- attrs,
            is_atom(var) and is_atom(ctx),
            reduce: acc,
            do: (acc -> add_fragment_arg(acc, fragment, String.to_atom(arg), var))

      _, acc ->
        acc
    end)
  end

  @doc """
  The type of a fragment's arg `{:filter, resource}`: a FilterBar's filter
  of the resource (its markers optional, so the value of a FilterBar whose
  reads are all in fragments fits).
  """
  def filter_arg_type(resource) do
    reads = for %{type: :read, name: n} <- Ash.Resource.Info.actions(resource), do: n
    {:map, [{@marker, {:optional, {:enum, [resource]}}}, {@reads, {:optional, {:enum, reads}}}]}
  end

  @doc """
  The type of a fragment's arg `{:table, resource}`: a DataTable's sort
  and hidden columns (its markers optional, as a filter's).
  """
  def table_arg_type(resource) do
    reads = for %{type: :read, name: n} <- Ash.Resource.Info.actions(resource), do: n

    {:map,
     [
       {:sort, {:optional, :string}},
       {:columns, {:list, :string}},
       {@marker, {:optional, {:enum, [resource]}}},
       {@reads, {:optional, {:enum, reads}}}
     ]}
  end

  @doc "The names of the `{name}` filters of a condition, with their positions."
  def filter_holes(nil), do: []
  def filter_holes({tag, cs}) when tag in [:and, :or], do: Enum.flat_map(cs, &filter_holes/1)
  def filter_holes({:not, c}), do: filter_holes(c)

  def filter_holes({:filter, %Expr{quoted: {name, _, ctx}} = e, _})
      when is_atom(name) and is_atom(ctx),
      do: [{name, %{line: e.line, column: e.column}}]

  def filter_holes(_), do: []

  @doc "The resource and the read actions of a filter's type, or nil."
  def filter_resource(type) do
    case Types.base(type) do
      {:map, fields} ->
        with {:enum, [resource]} <- Keyword.get(fields, @marker),
             {:enum, actions} <- Keyword.get(fields, @reads) do
          {resource, actions}
        else
          _ -> nil
        end

      _ ->
        nil
    end
  end

  # Checks ------------------------------------------------------------------------

  @doc "Checks `:pm-bind` on its node (`check/3`)."
  def check_as(%Directive{value: name} = d, %Component{module: module} = node, env) do
    ir = env[:component] && env.component.(module)

    case kind(ir) do
      nil ->
        {:error,
         [
           err(
             d,
             "#{short(module)} declares no `list_value` that `:pm-bind` binds (a filter, a page, a sort, or a table's sort and columns)."
           )
         ]}

      :filter ->
        check_filter(d, name, node, ir, env)

      :page ->
        check_written(node, [lv(ir, :page).prop], "the page")

      :table ->
        with {:ok, node} <- check_written(node, table_props(ir), "the hidden columns"),
             do: check_shows(node, ir)

      :sort ->
        fields = for c <- ir.collections, do: c.name
        check_written(node, [lv(ir, :sort).prop | fields], "the sort and its fields")
    end
  end

  def check_as(d, _node, _env),
    do: {:error, [err(d, "`:pm-bind` binds the list values of a component.")]}

  defp table_props(ir) do
    for name <- [:columns, :selection],
        lv = lv(ir, name),
        lv && lv.prop && name == :columns,
        do: lv.prop
  end

  defp check_written(node, props, what) do
    case Enum.find(node.attrs, &(String.to_atom(&1.name) in props)) do
      nil ->
        {:ok, node}

      attr ->
        {:error,
         [err(attr, "`:pm-bind` keeps #{what} in `#{attr.name}`; remove `#{attr.name}=...`.")]}
    end
  end

  # The searches of a FilterBar: each `<:search>` entry with a `:pm-where`.
  defp check_filter(d, name, node, ir, env) do
    type = Map.get(env.props, name)
    searches = for s <- node.slots, w = where_of(s), w != nil, do: {s, w}

    cond do
      searches == [] ->
        {:ok, node}

      filter_resource(type) == nil ->
        {_, w} = hd(searches)

        {:error,
         [
           err(
             w,
             "The searches of `#{name}` filter a read, which tells them its resource; no read takes `{#{name}}`. Add it to a read: `where {#{name}}`."
           )
         ]}

      true ->
        {resource, actions} = filter_resource(type)
        check_searches(d, node, ir, searches, resource, actions, env)
    end
  end

  defp where_of(%SlotEntry{ext: ext}), do: Enum.find(ext, &(&1.name == :where))

  defp check_searches(_d, node, ir, searches, resource, actions, env) do
    {slots, errors} =
      map_entries(node.slots, fn s ->
        case List.keyfind(searches, s, 0) do
          nil -> {:ok, s}
          {s, %Directive{} = w} -> search(s, w, resource, actions, ir, env)
        end
      end)

    names = for {s, _} <- searches, do: attr_text(s, "name")

    dups =
      for {name, n} <- Enum.frequencies(names),
          name != nil,
          n > 1,
          {s, _} = Enum.find(searches, fn {s, _} -> attr_text(s, "name") == name end),
          do: err(s, "Two searches are named `#{name}`; give each its own `name`.")

    case errors ++ dups do
      [] -> {:ok, %{node | slots: slots}}
      errors -> {:error, errors}
    end
  end

  defp search(s, w, resource, actions, ir, env) do
    {condition, inputs} = inputs(w.value)

    with :ok <- one_input(inputs, w),
         {:ok, typed} <- Check.condition(condition, resource, actions, env),
         named = named_inputs(typed),
         {:ok, s} <- input_attr(s, inputs != [] and named == [], ir),
         {:ok, s} <- inputs_attr(s, named, ir) do
      value = %{
        condition: typed,
        input: inputs != [] and named == [],
        inputs: Enum.map(named, &elem(&1, 0)),
        resource: resource
      }

      {:ok, Extension.put(s, %{w | value: value})}
    end
  end

  # A search takes the text (`{input}`) or named inputs (`{input.from}`),
  # not both.
  defp one_input(inputs, w) do
    if :text in inputs and Enum.any?(inputs, &(&1 != :text)),
      do:
        {:error,
         [
           err(
             w,
             "A search takes one text (`{input}`) or named inputs (`{input.from}`, `{input.to}`), not both."
           )
         ]},
      else: :ok
  end

  # The named inputs of a typed condition, in order: `[{name, kind}]`.
  defp named_inputs(typed) do
    {_, acc} =
      walk(typed, [], fn
        {:input, {name, kind}, _pos}, acc ->
          if List.keymember?(acc, name, 0), do: acc, else: acc ++ [{name, kind}]

        _, acc ->
          acc
      end)

    acc
  end

  defp walk(t, acc, fun) when is_tuple(t) do
    acc = fun.(t, acc)
    {t, t |> Tuple.to_list() |> Enum.reduce(acc, fn x, acc -> elem(walk(x, acc, fun), 1) end)}
  end

  defp walk(l, acc, fun) when is_list(l),
    do: {l, Enum.reduce(l, acc, fn x, acc -> elem(walk(x, acc, fun), 1) end)}

  defp walk(other, acc, _fun), do: {other, acc}

  # A search with named inputs: the entry's `inputs`, each with its name, its
  # label and the type of its input (by the field that it is compared with).
  defp inputs_attr(s, [], _ir), do: {:ok, s}

  defp inputs_attr(%SlotEntry{} = s, named, ir) do
    slot = Enum.find(ir.slots, &(&1.name == s.name))
    fields = (slot && slot.entry) || []

    cond do
      Enum.any?(s.attrs, &(&1.name == "inputs")) ->
        {:error, [err(s, "`:pm-where` with `{input.name}` sets `inputs`; remove `inputs=...`.")]}

      Keyword.has_key?(fields, :inputs) ->
        items =
          Enum.map_join(named, ", ", fn {name, kind} ->
            "%{name: #{inspect(Atom.to_string(name))}, label: #{inspect(humanize(name))}, type: #{inspect(input_type(kind))}}"
          end)

        source = "[" <> items <> "]"

        attr = %Attr{
          name: "inputs",
          value: %Expr{
            quoted: Code.string_to_quoted!(source),
            source: source,
            line: s.line,
            column: s.column
          },
          line: s.line,
          column: s.column
        }

        {:ok, %{s | attrs: s.attrs ++ [attr]}}

      true ->
        {:error,
         [
           err(
             s,
             "A search with named inputs (`{input.from}`) has a box for each, but `<:#{s.name}>` of #{short(ir.module)} declares no `inputs` to say so."
           )
         ]}
    end
  end

  defp input_type(:number), do: "number"
  defp input_type(:date), do: "date"
  defp input_type(:datetime), do: "datetime-local"
  defp input_type(:time), do: "time"
  defp input_type(_kind), do: "text"

  # `{input}` holes as `{:input, :text, pos}` values, and their names.
  defp inputs(condition) do
    {c, acc} = walk_inputs(condition, [])
    {c, Enum.reverse(acc)}
  end

  defp walk_inputs({:hole, %Expr{quoted: {:input, _, ctx}}, pos}, acc) when is_atom(ctx),
    do: {{:input, :text, pos}, [:text | acc]}

  defp walk_inputs(
         {:hole, %Expr{quoted: {{:., _, [{:input, _, ctx}, key]}, _, []}}, pos},
         acc
       )
       when is_atom(ctx),
       do: {{:input, {:named, key}, pos}, [key | acc]}

  defp walk_inputs(t, acc) when is_tuple(t) do
    {items, acc} = t |> Tuple.to_list() |> walk_inputs(acc)
    {List.to_tuple(items), acc}
  end

  defp walk_inputs(l, acc) when is_list(l), do: Enum.map_reduce(l, acc, &walk_inputs/2)
  defp walk_inputs(other, acc), do: {other, acc}

  defp input_attr(s, false, _ir), do: {:ok, s}

  defp input_attr(%SlotEntry{} = s, true, ir) do
    slot = Enum.find(ir.slots, &(&1.name == s.name))
    fields = (slot && slot.entry) || []

    cond do
      Enum.any?(s.attrs, &(&1.name == "input")) ->
        {:error, [err(s, "`:pm-where` with `{input}` sets `input`; remove `input=...`.")]}

      Keyword.has_key?(fields, :input) ->
        {:ok, %{s | attrs: s.attrs ++ [bool_attr("input", s)]}}

      true ->
        {:error,
         [
           err(
             s,
             "A search with `{input}` is a search box, but `<:#{s.name}>` of #{short(ir.module)} declares no `input` to say so."
           )
         ]}
    end
  end

  defp bool_attr(name, at),
    do: %Attr{
      name: name,
      value: %Expr{quoted: true, source: "true", line: at.line, column: at.column},
      line: at.line,
      column: at.column
    }

  defp attr_text(%SlotEntry{attrs: attrs}, name) do
    case Enum.find(attrs, &(&1.name == name)) do
      %Attr{value: {:string, text}} -> text
      _ -> nil
    end
  end

  # `:pm-visibility` of the columns: the entry's `show`.
  defp check_shows(node, ir) do
    {slots, errors} =
      map_entries(node.slots, fn s ->
        case Enum.find(s.ext, &(&1.name == :visibility)) do
          %Directive{value: value} = d when is_atom(value) -> show_entry(s, d, value, ir)
          _ -> {:ok, s}
        end
      end)

    if errors == [], do: {:ok, %{node | slots: slots}}, else: {:error, errors}
  end

  defp show_entry(s, d, value, ir) do
    with {:ok, s} <- show_attr(s, d, value, ir),
         do: {:ok, Extension.put(s, %{d | value: {:visibility, value}})}
  end

  # Each slot entry through `fun` (`{:ok, entry}` or `{:error, errors}`):
  # the entries, and the errors.
  defp map_entries(entries, fun) do
    Enum.map_reduce(entries, [], fn s, errors ->
      case fun.(s) do
        {:ok, s} -> {s, errors}
        {:error, more} -> {s, errors ++ more}
      end
    end)
  end

  defp show_attr(s, d, value, ir) do
    slot = Enum.find(ir.slots, &(&1.name == s.name))
    fields = (slot && slot.entry) || []

    cond do
      Enum.any?(s.attrs, &(&1.name == "show")) ->
        {:error, [err(d, "`:pm-visibility` sets `show`; remove `show=...`.")]}

      not Keyword.has_key?(fields, :show) ->
        {:error,
         [
           err(
             d,
             "`<:#{s.name}>` of #{short(ir.module)} declares no `show`, which `:pm-visibility` sets."
           )
         ]}

      true ->
        attr = %Attr{
          name: "show",
          value: %Expr{quoted: value, source: ":#{value}", line: d.line, column: d.column},
          line: d.line,
          column: d.column
        }

        {:ok, %{s | attrs: s.attrs ++ [attr]}}
    end
  end

  @doc """
  Checks `:pm-bind` on its node: a component that declares `list_value
  :selected` (a prop and the event that changes it), such as Tabs. The
  template does not write the prop; `:pm-bind` keeps it in the URL.
  """
  def check_url(%Directive{value: name} = d, %Component{module: module} = node, env)
      when is_atom(name) do
    ir = env[:component] && env.component.(module)

    case ir && lv(ir, :selected) do
      %{prop: prop, event: event} when not is_nil(prop) and not is_nil(event) ->
        case Enum.find(node.attrs, &(&1.name == Atom.to_string(prop))) do
          nil ->
            {:ok, node}

          attr ->
            {:error,
             [
               err(
                 attr,
                 "`:pm-bind` keeps the value in `#{attr.name}`; remove `#{attr.name}=...`."
               )
             ]}
        end

      _ ->
        {:error,
         [
           err(
             d,
             "#{short(module)} declares no `list_value :selected` (a prop and the event that changes it), which `:pm-bind` keeps in the URL."
           )
         ]}
    end
  end

  def check_url(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-bind` keeps a component's controlled value in the URL, under a name: `<Tabs label=\"Views\" :pm-bind=\"tab\">`."
         )
       ]}

  @doc "Checks `:pm-selectable` on its node: a DataTable with `:pm-bind` that declares a selection."
  def check_select(d, %Component{module: module} = node, env) do
    ir = env[:component] && env.component.(module)

    cond do
      not Enum.any?(node.ext, &(&1.name == :bind)) ->
        {:error,
         [
           err(
             d,
             "`:pm-selectable` binds the selection to the component's `:pm-bind` name; add `:pm-bind=\"table\"`."
           )
         ]}

      ir == nil or lv(ir, :selection) == nil ->
        {:error,
         [
           err(
             d,
             "#{short(module)} declares no `list_value :selection`, which `:pm-selectable` binds."
           )
         ]}

      true ->
        {:ok, node}
    end
  end

  def check_select(d, _node, _env),
    do: {:error, [err(d, "`:pm-selectable` is a flag of a component.")]}

  @doc """
  Checks `:pm-search-counts`: a FilterBar with `:pm-bind`, whose `search` entries take a
  `count`. The lowering finds the read that takes the filter.
  """
  def check_facets(d, %Component{module: module} = node, env) do
    ir = env[:component] && env.component.(module)

    counts? = Enum.any?((ir && ir.slots) || [], &search_count?/1)

    cond do
      not (Enum.any?(node.ext, &(&1.name == :bind)) and kind(ir) == :filter) ->
        {:error,
         [err(d, "`:pm-search-counts` counts the searches of a FilterBar with `:pm-bind`.")]}

      not counts? ->
        {:error,
         [
           err(
             d,
             "#{short(module)} has no `count` in its `search` entries, which `:pm-search-counts` fills."
           )
         ]}

      true ->
        {:ok, node}
    end
  end

  def check_facets(d, _node, _env),
    do:
      {:error,
       [err(d, "`:pm-search-counts` counts the searches of a FilterBar with `:pm-bind`.")]}

  defp search_count?(%{name: :search, entry: entry}) when is_list(entry),
    do: Keyword.has_key?(entry, :count)

  defp search_count?(_slot), do: false

  @doc """
  Checks `:pm-saved-filters` on its node: a FilterBar with `:pm-bind`. `server
  MyApp.FilterPreset` names a resource with `PyroManiac.FilterPresets`
  whose `for_page`, `create`, `update` and `destroy` have RPC actions; the
  directive's value becomes `{:server, resource, %{read:, create:, update:,
  destroy:}}` (their RPC functions).
  """
  def check_presets(d, %Component{module: module} = node, env) do
    ir = env[:component] && env.component.(module)

    cond do
      not (Enum.any?(node.ext, &(&1.name == :bind)) and kind(ir) == :filter) ->
        {:error, [err(d, "`:pm-saved-filters` saves the filter of a FilterBar with `:pm-bind`.")]}

      match?({:server, _}, d.value) ->
        {:server, resource} = d.value

        with {:ok, rpc} <- preset_rpc(d, resource),
             do: {:ok, Extension.put(node, %{d | value: {:server, resource, rpc}})}

      true ->
        {:ok, node}
    end
  end

  def check_presets(d, _node, _env),
    do: {:error, [err(d, "`:pm-saved-filters` is a directive of a FilterBar.")]}

  @preset_actions [read: :for_page, create: :create, update: :update, destroy: :destroy]

  defp preset_rpc(d, resource) do
    if PyroManiac.FilterPresets.storage?(resource) do
      found =
        for {key, action} <- @preset_actions,
            do: {key, action, Schema.rpc_function(resource, action)}

      preset_functions(d, resource, found, for({_key, action, nil} <- found, do: action))
    else
      {:error,
       [
         err(
           d,
           "`#{inspect(resource)}` is not a resource with `PyroManiac.FilterPresets`, which stores the presets: add the extension to it, or use `:pm-saved-filters=\"client\"`."
         )
       ]}
    end
  end

  defp preset_functions(_d, _resource, found, []),
    do: {:ok, Map.new(found, fn {key, _action, fun} -> {key, fun} end)}

  defp preset_functions(d, resource, _found, missing) do
    {:error,
     [
       err(
         d,
         "#{Schema.short(resource)} has no RPC action for #{Enum.map_join(missing, ", ", &"`#{&1}`")}: add `expose #{inspect(missing)}` to its `pyro_maniac` section (`PyroManiac.Resource`), with `PyroManiac.Domain.Typescript` on its domain."
       )
     ]}
  end

  # `:pm-column` columns --------------------------------------------------------------

  @doc """
  The `:pm-column` columns of a component with a read of `resource` (by
  `action`): each entry with `:pm-column` gets its `id` and `label` (when not
  written), and its directive the field. Returns `{:ok, node}` or
  `{:error, errors}`.
  """
  def check_fields(%Component{} = node, resource, action, env) do
    ir = env[:component] && env.component.(node.module)
    expose = Schema.exposed(resource, action)

    {slots, errors} =
      map_entries(node.slots, fn s ->
        case Enum.find(s.ext, &(&1.name == :column)) do
          %Directive{value: %Expr{}} = d -> field_column(s, d, resource, expose, ir)
          _ -> {:ok, s}
        end
      end)

    if errors == [], do: {:ok, %{node | slots: slots}}, else: {:error, errors}
  end

  # The number options of `format/3` (`Pyro.Format`, kind `:number`) on a
  # number column: `<:col :pm-column={:hours} min_fraction={2}
  # max_fraction={2} />` shows `7.50`. The directive takes them off the
  # entry; the cell's presenter gets them.
  @number_options ~w(min_fraction max_fraction)

  defp number_options(s, info) do
    {given, attrs} = Enum.split_with(s.attrs, &(&1.name in @number_options))

    given
    |> Enum.reduce_while({:ok, %{}}, fn attr, {:ok, acc} ->
      case number_option(attr, info.kind) do
        {:ok, n} -> {:cont, {:ok, Map.put(acc, String.to_atom(attr.name), n)}}
        {:error, message} -> {:halt, {:error, [err(attr, message)]}}
      end
    end)
    |> case do
      {:ok, %{min_fraction: min, max_fraction: max}} when min > max ->
        {:error, [err(s, "`min_fraction` (#{min}) is more than `max_fraction` (#{max}).")]}

      {:ok, number} ->
        {:ok, %{s | attrs: attrs}, number}

      error ->
        error
    end
  end

  defp number_option(%Attr{value: %Expr{quoted: n}}, :number) when is_integer(n) and n in 0..20,
    do: {:ok, n}

  defp number_option(attr, :number),
    do: {:error, "`#{attr.name}` is a number of digits from 0 to 20: `#{attr.name}={2}`."}

  defp number_option(attr, _kind),
    do: {:error, "`#{attr.name}` formats a number column; this column is not a number."}

  defp field_column(s, %Directive{value: %Expr{quoted: name}} = d, resource, expose, ir)
       when is_atom(name) and name not in [nil, true, false] do
    slot = ir && Enum.find(ir.slots, &(&1.name == s.name))
    fields = (slot && slot.entry) || []

    with {:ok, info} <- column_field(resource, name, d),
         {:ok, s, narrowed} <- column_flags(s),
         {:ok, s, number} <- number_options(s, info) do
      attrs = column_attrs(s, d, name, fields) |> number_align(info, d, fields)

      sortable? =
        info.kind not in [:relationship, :attachments] and
          Schema.in_list?((expose && expose.sort) || [], [name]) and
          Map.get(narrowed, :sortable, true)

      value =
        Map.merge(info, %{
          field: name,
          resource: resource,
          client: Schema.client(resource, name),
          sortable: sortable?,
          filterable: Map.get(narrowed, :filterable, true),
          number: number
        })

      {:ok, Extension.put(%{s | attrs: attrs}, %{d | value: value})}
    end
  end

  defp field_column(_s, d, _resource, _expose, _ir),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-column` names a field of the read's resource: `:pm-column={:batch_number}`."
         )
       ]}

  # `sortable={false}` and `filterable={false}` on a `:pm-column` entry: the
  # column does not sort by its field, the FilterBar of its read does not
  # offer it. They narrow what the resource's `expose` allows, never widen
  # it; the directive takes them off the entry.
  @column_flags ~w(sortable filterable)

  defp column_flags(s) do
    {flags, attrs} = Enum.split_with(s.attrs, &(&1.name in @column_flags))

    Enum.reduce_while(flags, {:ok, %{s | attrs: attrs}, %{}}, fn attr, {:ok, s, acc} ->
      case attr.value do
        %Expr{quoted: false} ->
          {:cont, {:ok, s, Map.put(acc, String.to_atom(attr.name), false)}}

        _ ->
          {:halt,
           {:error,
            [
              err(
                attr,
                "`#{attr.name}` on a `:pm-column` column only turns off what the resource exposes: `#{attr.name}={false}`."
              )
            ]}}
      end
    end)
  end

  # A number column is aligned to the end (`align={:end}`), as numbers are
  # compared by their digits, unless the entry sets `align`.
  defp number_align(attrs, %{kind: :number}, d, fields) do
    if Keyword.has_key?(fields, :align) and not Enum.any?(attrs, &(&1.name == "align")),
      do:
        attrs ++
          [
            %Attr{
              name: "align",
              value: %Expr{quoted: :end, source: ":end", line: d.line, column: d.column},
              line: d.line,
              column: d.column
            }
          ],
      else: attrs
  end

  defp number_align(attrs, _info, _d, _fields), do: attrs

  # The `id` and `label` of a `:pm-column` column, unless it gives them.
  defp column_attrs(s, d, name, fields) do
    s.attrs ++
      for {key, text} <- [id: Atom.to_string(name), label: humanize(name)],
          Keyword.has_key?(fields, key),
          not Enum.any?(s.attrs, &(&1.name == Atom.to_string(key))),
          do: %Attr{
            name: Atom.to_string(key),
            value: {:string, text},
            line: d.line,
            column: d.column
          }
  end

  @doc false
  # A `:pm-column` column whose component has a `:pm-read` that did not check: the
  # read has the error; the column gets its `id` and `label` to say no more.
  def failed_column(s, %Directive{value: %Expr{quoted: name}} = d, env) when is_atom(name) do
    ir = env[:component] && env[:parent] && env.component.(env.parent.module)
    slot = ir && Enum.find(ir.slots, &(&1.name == s.name))
    %{s | attrs: column_attrs(s, d, name, (slot && slot.entry) || [])}
  end

  def failed_column(s, _d, _env), do: s

  defp column_field(resource, name, d) do
    case Ash.Resource.Info.public_relationship(resource, name) do
      %{cardinality: :one, destination: dest} ->
        {:ok, %{kind: :relationship, destination: dest}}

      %{} ->
        if attachments?(resource, name),
          do: {:ok, %{kind: :attachments}},
          else: many_error(resource, name, d)

      nil ->
        case Schema.field(resource, [name]) do
          {:ok, info} ->
            {:ok,
             %{kind: info.kind, type: field_type(info.field), meaning: meaning(resource, info)}}

          {:error, message} ->
            {:error, [err(d, message)]}
        end
    end
  end

  defp many_error(resource, name, d) do
    {:error,
     [
       err(
         d,
         "`#{name}` of #{Schema.short(resource)} is a list of records; a column shows one value."
       )
     ]}
  end

  @doc """
  Whether a relationship of a resource holds the files of an AshStorage
  `has_many_attached`.
  """
  def attachments?(resource, name) do
    # AshStorage is optional: no compile-time reference to its modules.
    info = Module.concat([AshStorage, Info])

    Code.ensure_loaded?(info) and AshStorage in Spark.extensions(resource) and
      Enum.any?(info.attachments(resource), &(&1.name == name and &1.type == :many))
  end

  defp field_type(%{type: type}) do
    case Ash.Type.get_type(type) do
      Ash.Type.Decimal -> :decimal
      Ash.Type.Float -> :float
      Ash.Type.Integer -> :integer
      _ -> nil
    end
  end

  defp field_type(_), do: nil

  # The meaning of the field's type (ash_localize), an aggregate's by its type.
  defp meaning(resource, %{field: %Ash.Resource.Aggregate{} = aggregate}) do
    case Ash.Resource.Info.aggregate_type(resource, aggregate) do
      {:ok, type} -> PyroManiac.Localize.meaning(type, aggregate.constraints || [])
      _ -> nil
    end
  end

  defp meaning(_resource, %{field: %{type: type} = field}),
    do: PyroManiac.Localize.meaning(type, Map.get(field, :constraints) || [])

  defp meaning(_resource, _info), do: nil

  @doc "A field's name as a label: `brew_date` is \"Brew date\"."
  def humanize(name) do
    text = name |> Atom.to_string() |> String.trim_trailing("?") |> String.replace("_", " ")
    String.capitalize(String.slice(text, 0, 1)) <> String.slice(text, 1..-1//1)
  end
end
