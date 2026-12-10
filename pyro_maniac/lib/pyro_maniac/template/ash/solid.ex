defmodule PyroManiac.Template.Ash.Solid do
  @moduledoc """
  The Solid lowering of the Ash directives (`PyroManiac.Template.Ash`): the
  setup lines that read through the runtime hooks of `pyro-maniac-solid`.

  A read on a component (`:pm-read="batches <- Batch.read where stage !=
  :dumped page {pager}"`) gives:

      const readL4C9 = pyroCreateRead({
        action: "listBatches",
        fields: ["id", "batchNumber", { recipe: ["id", "name"] }],
        filter: () => pyroAllOf([{ stage: { notEq: "dumped" } }]),
        page: () => pyroPageOf(pager(), true),
      });
      const readL4C9State = () => readL4C9;

  `readL4C9` is the read's state (the component's collection reads
  `readL4C9.rows`); the second line is there when the read's name is bound
  in the whole template, which reads `batches` as `readL4C9State()`. A
  read on an element binds its name to the rows (`const lines =
  pyroRowsOf(readL4C9);`), a get to its record (`const batch =
  pyroRecordOf(getL4C9);`).

  The import comes from the package of the runtime, `pyro-maniac-solid`
  (`config :pyro_maniac, solid_package: "..."` changes it), each function
  under its `pyro` alias (`import { createRead as pyroCreateRead }`,
  `Pyro.Template.Extension.alias_imports/1`), which the lines call, so
  that no variable of the template hides it.
  """

  alias Pyro.Template.{Attr, Component, Directive, Element, Expr, Extension, If, Slot, SlotEntry}
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Fields, Query, Schema, SolidActions, SolidBoards, SolidLists, To}

  @doc false
  def package, do: Application.get_env(:pyro_maniac, :solid_package, "pyro-maniac-solid")

  @doc false
  def const(%Directive{} = d), do: Pyro.IR.Names.camel(Ash.hidden(d))

  @doc "The accessor of a read's name, or of an `:pm-bind` name, in the whole template."
  def bound(%Directive{name: :read, value: %Query{name: name, source: %{type: :action}}} = d),
    do: %{name => const(d) <> "State"}

  def bound(%Directive{name: :bind, value: name}) when is_atom(name),
    do: SolidLists.bound(name)

  def bound(_d), do: %{}

  @doc """
  Lowers one directive (`Pyro.Template.Extension.lower/4`). The first
  directive of the template also writes the list values
  (`PyroManiac.Template.Ash.SolidLists`).
  """
  def lower(%Directive{} = d, node, ctx) do
    ctx = Map.put_new_lazy(ctx, :lists, fn -> SolidLists.info(ctx) end)
    lower_one(d, node, ctx)
  end

  @doc """
  The options of a read that gives the options of an input's key
  (`<Combobox :pm-field={:brewer_id} :pm-options="...">`): its RPC function, its
  filter, sort and arguments, as the lines of an object.
  """
  def relation_options(%Query{} = q, ctx) do
    sort =
      case Enum.map(q.sort, &sort_ts(&1, ctx)) do
        [] -> []
        items -> ["sort: () => pyroSortInput([" <> Enum.join(items, ", ") <> "])"]
      end

    lines =
      [~s(rpc: #{Jason.encode!(q.resolved.rpc)})] ++
        filter_options(q, ctx) ++ input_options(q, ctx) ++ sort

    {lines, helpers_in(Enum.join(lines, "\n"))}
  end

  # The hook of a read or a get, its own options, and the options after the
  # common ones (realtime, a board, a range).
  defp hook_options(:read, q, node, ctx) do
    {"createRead",
     read_options(
       q,
       ctx,
       SolidBoards.sort(node) ++ PyroManiac.Template.Ash.SolidGrouped.sort(node)
     ),
     PyroManiac.Template.Ash.SolidLive.read_options(node, ctx) ++
       SolidBoards.read_options(node, ctx)}
  end

  defp hook_options(:get, q, node, ctx),
    do:
      {"createGet", get_options(q, ctx),
       PyroManiac.Template.Ash.SolidLive.read_options(node, ctx)}

  defp lower_one(%Directive{name: kind, value: %Query{} = q} = d, node, ctx)
       when kind in [:read, :get] do
    all = all_directives(ctx)
    check_names!(d, all, ctx)
    loop = loop_params(q, all)

    collection? = Ash.fills_collection?(node, d)

    paths =
      paths(d, q, node, collection?, all, ctx) ++
        SolidBoards.paths(node) ++ Enum.map(q.load, & &1.names)

    title? = layer_title?(d, all, ctx)
    paths = if title?, do: Enum.uniq(paths ++ [[:label]]), else: paths
    check_exposed!(d, q, paths, ctx)
    paths = with_version(paths, q.resolved.resource)
    fields = Fields.selection(q.resolved.resource, paths)
    name = const(d)

    {hook, extra, tail} = hook_options(kind, q, node, ctx)

    options =
      [
        ~s(action: #{Jason.encode!(q.resolved.rpc)}),
        ~s(resource: #{Jason.encode!(inspect(q.resolved.resource))}),
        "fields: " <> fields_ts(fields)
      ] ++
        label_options(q, paths) ++
        filter_options(q, ctx) ++
        input_options(q, ctx) ++
        extra ++
        list_options(d, ctx) ++
        wait_options(d, q, ctx) ++
        expand_options(node, collection?) ++
        tail

    row = ts_type(Fields.record_type(q.resolved.resource, paths))

    lines =
      ["const #{name} = #{Pyro.IR.Names.pyro(hook)}<#{row}>({"] ++
        Enum.map(options, &"  #{&1},") ++ ["});"]

    {binding, helpers} = binding_lines(d, node, {collection?, title?, all}, ctx)

    used = [hook | helpers] ++ helpers_in(Enum.join(options, "\n"))

    node = if collection?, do: SolidLists.selected_rows(node, ctx), else: node
    node = if expand_options(node, collection?) != [], do: expand_attr(node, d), else: node

    {node, edit_lines, edit_imports} =
      case node do
        %Component{} when collection? -> SolidActions.edits(d, node, rows_prop(node, d))
        _ -> {node, [], []}
      end

    if loop == [] do
      %{
        node: node,
        setup: lines ++ binding ++ edit_lines,
        imports:
          [~s(import { #{Enum.join(Enum.uniq(used), ", ")} } from "#{package()}";)] ++
            edit_imports
      }
    else
      per_item(d, q, node, %{
        loop: loop,
        lines: lines,
        extra: binding -- binding_consts(kind, q, name),
        edits: edit_lines,
        used: used,
        collection?: collection?,
        ctx: ctx
      })
    end
  end

  defp lower_one(%Directive{name: :to, value: %To{} = to} = d, node, ctx) do
    lower_to(to, d, node, ctx)
  end

  defp lower_one(%Directive{name: :bind} = d, %Component{} = node, ctx) do
    case PyroManiac.Template.Ash.Lists.bind_kind(node) do
      :value -> SolidLists.lower_url(d, node, ctx)
      _ -> SolidLists.lower_as(d, node, ctx)
    end
  end

  defp lower_one(%Directive{name: :field} = d, %Component{} = node, ctx),
    do: SolidActions.lower_input(d, node, ctx)

  defp lower_one(%Directive{name: :column} = d, node, ctx),
    do: SolidLists.lower_field(d, node, ctx)

  defp lower_one(%Directive{name: :run} = d, node, ctx), do: SolidActions.lower_run(d, node, ctx)

  defp lower_one(%Directive{name: :"if-can"} = d, node, ctx),
    do: SolidActions.lower_can(d, node, ctx)

  defp lower_one(%Directive{name: :form} = d, node, ctx),
    do: SolidActions.lower_form(d, node, ctx)

  defp lower_one(%Directive{}, node, _ctx), do: %{node: node}

  # A read of a resource with `conflicts` loads the version of its records:
  # an update outside a form sends the version of the record it shows.
  defp with_version(paths, resource) do
    case PyroManiac.Resource.Info.version_attribute(resource) do
      nil -> paths
      version -> if [version] in paths, do: paths, else: paths ++ [[version]]
    end
  end

  # The const lines of a read's or a get's own binding, which a read for
  # each item does not have.
  defp binding_consts(:get, q, name),
    do: [
      "const #{Pyro.IR.Names.camel(q.name)} = pyroRecordOf(#{name});",
      "pyroTitleLayer(() => #{name}.record?.label);"
    ]

  defp binding_consts(:read, q, name),
    do: [
      "const #{Pyro.IR.Names.camel(q.name)} = pyroRowsOf(#{name});",
      "const #{name}State = () => #{name};"
    ]

  defp binding_lines(%Directive{name: :get} = d, _node, {_collection?, true, _all}, _ctx) do
    name = const(d)

    {[
       "const #{Pyro.IR.Names.camel(d.value.name)} = pyroRecordOf(#{name});",
       "pyroTitleLayer(() => #{name}.record?.label);"
     ], ["recordOf", "titleLayer"]}
  end

  defp binding_lines(%Directive{name: :get} = d, _node, _flags, _ctx),
    do:
      {["const #{Pyro.IR.Names.camel(d.value.name)} = pyroRecordOf(#{const(d)});"], ["recordOf"]}

  defp binding_lines(%Directive{} = d, %Component{} = node, {true, _title?, all}, ctx) do
    name = const(d)
    {follow, used} = SolidLists.follow_lines(d, node, name, ctx)

    if d.value.name in Keyword.keys(Ash.template_wide(all)),
      do: {["const #{name}State = () => #{name};"] ++ follow, used},
      else: {follow, used}
  end

  defp binding_lines(%Directive{} = d, _node, _flags, _ctx),
    do: {["const #{Pyro.IR.Names.camel(d.value.name)} = pyroRowsOf(#{const(d)});"], ["rowsOf"]}

  # A read or a get that takes a variable of a `:for` or of a slot's `:let`
  # runs once for each item: `createFamily` makes it the first time that an
  # item asks for it (`readL3C7.at(b)`), the item given to the read as a
  # value that follows the item's current record.
  defp per_item(d, q, node, l) do
    if l.edits != [] or l.extra != [] or var_used?(l.ctx.component.template, q.name) do
      raise!(
        d,
        l.ctx,
        "this read takes `#{elem(hd(l.loop), 2)}`, a variable of a `:for` or a slot's `:let`, so it runs once for each item; inline edits, a selection and a name read in the whole template need one read.",
        "read the list once, or pass the item to an app component that reads it."
      )
    end

    name = const(d)
    params = Enum.map_join(l.loop, ", ", &"#{l.ctx.ts.(&1)}: any")
    [first | rest] = l.lines
    call = String.replace_prefix(first, "const #{name} = ", "")

    ahead = eager_rows(d, l)

    lines =
      ["const #{name} = pyroCreateFamily((#{params}) => #{call}"] ++
        Enum.drop(rest, -1) ++
        ["}));"] ++
        if(ahead, do: ["pyroEachItem(#{name}, () => #{ahead}.rows);"], else: [])

    at = {:helper, :any, :"#{name}.at", l.loop}
    hidden = Ash.hidden(d)

    {node, helpers} =
      cond do
        d.name == :get ->
          {node |> substitute(hidden, at) |> substitute(q.name, {:helper, :any, :recordOf, [at]}),
           ["recordOf"]}

        l.collection? ->
          {substitute(node, hidden, at), []}

        true ->
          {substitute(node, q.name, {:helper, :any, :rowsOf, [at]}), ["rowsOf"]}
      end

    used =
      Enum.uniq(
        (l.used -- ["recordOf", "rowsOf", "titleLayer"]) ++
          ["createFamily"] ++ helpers ++ if(ahead, do: ["eachItem"], else: [])
      )

    %{
      node: node,
      setup: lines,
      imports: [~s(import { #{Enum.join(used, ", ")} } from "#{package()}";)]
    }
  end

  # A read of a row in an `<:expansion :pm-preload>` of a component that a read
  # fills: the const of that read, whose rows read ahead.
  defp eager_rows(d, %{loop: [_one], ctx: ctx}) do
    path = path_to(ctx.component.template, d) || []

    path
    |> Enum.zip(Enum.drop(path, 1))
    |> Enum.find_value(fn
      {%Component{ext: ext}, %SlotEntry{name: :expansion} = s} ->
        with true <- eager?(s),
             %Directive{name: :read} = read <- Enum.find(ext, &(&1.name == :read)) do
          const(read)
        else
          _ -> nil
        end

      _ ->
        nil
    end)
  end

  defp eager_rows(_d, _l), do: nil

  defp var_used?({:var, _, name}, name), do: true
  defp var_used?(%Expr{typed: typed}, name), do: var_used?(typed, name)

  defp var_used?(%{__struct__: _} = s, name),
    do: s |> Map.from_struct() |> Map.values() |> var_used?(name)

  defp var_used?(%{} = m, name), do: var_used?(Map.values(m), name)
  defp var_used?(l, name) when is_list(l), do: Enum.any?(l, &var_used?(&1, name))
  defp var_used?(t, name) when is_tuple(t), do: var_used?(Tuple.to_list(t), name)
  defp var_used?(_other, _name), do: false

  defp substitute({:param, _, name}, name, with), do: with

  defp substitute(%{__struct__: _} = s, name, with),
    do:
      struct(
        s.__struct__,
        Map.new(Map.from_struct(s), fn {k, v} -> {k, substitute(v, name, with)} end)
      )

  defp substitute(%{} = m, name, with),
    do: Map.new(m, fn {k, v} -> {k, substitute(v, name, with)} end)

  defp substitute(l, name, with) when is_list(l), do: Enum.map(l, &substitute(&1, name, with))

  defp substitute(t, name, with) when is_tuple(t),
    do: t |> Tuple.to_list() |> Enum.map(&substitute(&1, name, with)) |> List.to_tuple()

  defp substitute(other, _name, _with), do: other

  # The first `:pm-get` of a component with a route reads its record's label,
  # the title of a layer that shows the component (`titleLayer`).
  defp layer_title?(%Directive{name: :get} = d, all, ctx) do
    ctx.component.route != nil and
      match?(
        %Directive{line: l, column: c} when {l, c} == {d.line, d.column},
        Enum.find(all, &(&1.name == :get))
      )
  end

  defp layer_title?(_d, _all, _ctx), do: false

  # The collection prop that a read fills: the attribute at the directive's place.
  defp rows_prop(%Component{attrs: attrs}, d) do
    case Enum.find(attrs, &(&1.line == d.line and &1.column == d.column)) do
      %Attr{name: name} -> name
      nil -> nil
    end
  end

  defp check_exposed!(d, q, paths, ctx) do
    exposed = Schema.exposed(q.resolved.resource, q.resolved.action)

    case Fields.not_exposed(q.resolved.resource, exposed.loads, paths) do
      [] ->
        :ok

      [path | _] ->
        raise!(
          d,
          ctx,
          "the template reads `#{Enum.join(path, ".")}` of #{Schema.short(q.resolved.resource)}, which `expose #{inspect(q.resolved.action)}` does not load.",
          "add it to the resource: `#{Schema.expose_line(q.resolved.action, :loads, exposed.loads, path)}`."
        )
    end
  end

  # The `label` of the records (`Fields.labels/2`), when the template reads it.
  defp label_options(q, paths) do
    case Fields.labels(q.resolved.resource, paths) do
      empty when empty == %{} -> []
      labels -> ["labels: " <> Jason.encode!(labels)]
    end
  end

  # A route of the server: its path as the link, which the runtime loads in
  # full (`pyroManiacServerRoute`), past the app's router.
  defp lower_to(%To{server: path}, d, node, _ctx) when is_binary(path) do
    register = ~s|pyroManiacServerRoute(#{Jason.encode!(path)});|
    imports = [~s(import { pyroManiacServerRoute } from "#{package()}";)]

    if Enum.any?(node.attrs, &(&1.line == d.line and &1.column == d.column)) do
      attrs =
        Enum.map(node.attrs, fn
          %Attr{value: %Expr{} = e} = a when a.line == d.line and a.column == d.column ->
            %{a | value: %{e | typed: {:lit, :string, path}}}

          a ->
            a
        end)

      %{node: %{node | attrs: attrs}, setup: [register], imports: imports}
    else
      %{event: event} = Pyro.Component.Info.ir(node.module).navigation
      go = {:helper, :any, :pyroManiacGoServer, [{:lit, :string, path}]}

      attr = %Attr{
        name: "on_#{event}",
        value: %Expr{typed: go, source: "", line: d.line, column: d.column},
        line: d.line,
        column: d.column
      }

      %{
        node: %{node | attrs: node.attrs ++ [attr]},
        imports: [~s(import { pyroManiacGoServer } from "#{package()}";)]
      }
    end
  end

  defp lower_to(to, d, node, ctx) do
    to = with_route!(to, d, ctx)

    if PyroManiac.ServerRoute.server_route?(to.resolved.module),
      do: lower_server_route(to, d, node),
      else: lower_page_to(to, d, node, ctx)
  end

  # A route module of the server (`use PyroManiac.ServerRoute`): the path
  # that its params fill, loaded in full (`pyroManiacServerRoute` matches
  # it by the route's pattern).
  defp lower_server_route(to, d, node) do
    {spec, values} = href_spec(to, :page, nil)
    args = [{:lit, :string, Jason.encode!(spec)} | values]
    register = ~s|pyroManiacServerRoute(#{Jason.encode!(to.resolved.route)});|

    if Enum.any?(node.attrs, &(&1.line == d.line and &1.column == d.column)) do
      typed = {:helper, :string, :pyro_maniac_href, args}

      attrs =
        Enum.map(node.attrs, fn
          %Attr{value: %Expr{} = e} = a when a.line == d.line and a.column == d.column ->
            %{a | value: %{e | typed: typed}}

          a ->
            a
        end)

      %{
        node: %{node | attrs: attrs},
        setup: [register],
        imports: [~s(import { pyroManiacHref, pyroManiacServerRoute } from "#{package()}";)]
      }
    else
      %{event: event} = Pyro.Component.Info.ir(node.module).navigation
      go = {:helper, :any, :pyroManiacGoServerHref, args}

      attr = %Attr{
        name: "on_#{event}",
        value: %Expr{typed: go, source: "", line: d.line, column: d.column},
        line: d.line,
        column: d.column
      }

      %{
        node: %{node | attrs: node.attrs ++ [attr]},
        imports: [~s(import { pyroManiacGoServerHref } from "#{package()}";)]
      }
    end
  end

  defp lower_page_to(to, d, node, ctx) do
    open = open_of(node)

    from =
      case from_read(d, node, ctx) do
        %Directive{} = read -> {:param, :any, Ash.hidden(read)}
        nil -> nil
      end

    {spec, values} = href_spec(to, open, from)
    args = [{:lit, :string, Jason.encode!(spec)} | values]
    typed = {:helper, :string, :pyro_maniac_href, args}

    # The attribute that `check` added at the directive's place, or the
    # handler of a component's `navigation event:`.
    if Enum.any?(node.attrs, &(&1.line == d.line and &1.column == d.column)) do
      attrs =
        Enum.map(node.attrs, fn
          %Attr{value: %Expr{} = e} = a
          when a.line == d.line and a.column == d.column ->
            %{a | value: %{e | typed: typed}}

          a ->
            a
        end)

      %{
        node: %{node | attrs: attrs},
        imports: [~s(import { pyroManiacHref } from "#{package()}";)]
      }
    else
      %{event: event} = Pyro.Component.Info.ir(node.module).navigation
      go = {:helper, :any, :pyroManiacGo, args}

      attr = %Attr{
        name: "on_#{event}",
        value: %Expr{typed: go, source: "", line: d.line, column: d.column},
        line: d.line,
        column: d.column
      }

      %{
        node: %{node | attrs: node.attrs ++ [attr]},
        imports: [~s(import { pyroManiacGo } from "#{package()}";)]
      }
    end
  end

  # A target that was compiling when the link was checked (pages that link to
  # each other) is checked now, when every module is compiled.
  defp with_route!(%To{resolved: %{route: nil} = r} = to, d, ctx) do
    with {:ok, route} <- PyroManiac.Template.Ash.Check.target(to),
         :ok <- PyroManiac.Template.Ash.Check.with_target(r.module, r.with, nil) do
      %{to | resolved: %{r | route: route}}
    else
      {:error, [%{message: message} | _]} ->
        raise!(d, ctx, message, "link to a page with a route, and give each of its params.")
    end
  end

  defp with_route!(to, _d, _ctx), do: to

  defp all_directives(ctx) do
    nodes =
      ctx.component.template ++
        Enum.flat_map(Map.values(ctx.component.fragments || %{}), & &1.nodes)

    for {%Directive{extension: Ash} = d, _node} <- Extension.occurrences(nodes), do: d
  end

  # The names that are consts of the setup: those of the reads on elements and
  # of the gets, which must not repeat.
  defp check_names!(%Directive{value: %Query{name: name}} = d, all, ctx) do
    same =
      for %Directive{name: kind, value: %Query{name: ^name}} = other <- all,
          kind in [:read, :get],
          do: other

    if length(same) > 1 and (d.name == :get or Enum.any?(same, &(&1.name == :get))) do
      raise!(
        d,
        ctx,
        "`#{name}` names #{length(same)} reads or gets of this template.",
        "give each its own name."
      )
    end

    case Enum.find(variables(ctx), &(elem(&1, 0) == name)) do
      nil ->
        :ok

      {_, what} ->
        raise!(d, ctx, "`#{name}` names a #{d.name} and #{what}.", "give each its own name.")
    end
  end

  # The variables of the template's `:for`s and slot entries' `:let`s, with
  # what names them.
  defp variables(ctx) do
    nodes =
      ctx.component.template ++
        Enum.flat_map(Map.values(ctx.component.fragments || %{}), & &1.nodes)

    Pyro.Template.reduce(nodes, [], fn
      %Pyro.Template.For{var: var, index: index}, acc ->
        acc ++
          for(v <- [var, index], is_atom(v) and v != nil, do: {v, "the variable of a `:for`"})

      %Component{slots: slots}, acc ->
        acc ++
          for %SlotEntry{let: let, name: slot} <- slots,
              name = let_name(let),
              name != nil,
              do: {name, "the `:let` of `<:#{slot}>`"}

      _node, acc ->
        acc
    end)
  end

  # The variables of a `:for` or of a slot's `:let` that a read takes
  # (`[{:param, type, name}]`): the values that are not props, template
  # bindings, or the records of the reads and gets that run once. A read of
  # an item's record (a get in a `:for`) runs for each item too.
  defp loop_params(%Query{} = q, all) do
    own = once_names(all)
    Enum.uniq_by(for({:param, _, n} = p <- param_terms(q), n not in own, do: p), &elem(&1, 2))
  end

  @doc false
  # Whether a read or a get runs once for each item of a loop.
  def per_item?(%Directive{value: %Query{} = q}, ctx),
    do: loop_params(q, all_directives(ctx)) != []

  defp once_names(all) do
    queries = for %Directive{value: %Query{}} = o <- all, do: o
    names = fn ds -> Enum.flat_map(ds, &[&1.value.name, Ash.hidden(&1)]) end

    Stream.iterate(queries, fn once ->
      own = names.(once)
      Enum.filter(once, fn o -> Enum.all?(params(o.value), &(&1 in own)) end)
    end)
    |> Stream.chunk_every(2, 1)
    |> Enum.find_value(fn [a, b] -> if length(a) == length(b), do: names.(b) end)
  end

  defp param_terms(term) do
    case term do
      {:param, _, _} = p -> [p]
      %Expr{typed: typed} -> param_terms(typed)
      %_{} = s -> s |> Map.from_struct() |> Map.values() |> param_terms()
      %{} = m -> param_terms(Map.values(m))
      l when is_list(l) -> Enum.flat_map(l, &param_terms/1)
      t when is_tuple(t) -> param_terms(Tuple.to_list(t))
      _ -> []
    end
  end

  defp params(term) do
    case term do
      {:param, _, name} -> [name]
      %Expr{typed: typed} -> params(typed)
      %_{} = s -> s |> Map.from_struct() |> Map.values() |> params()
      %{} = m -> params(Map.values(m))
      l when is_list(l) -> Enum.flat_map(l, &params/1)
      t when is_tuple(t) -> params(Tuple.to_list(t))
      _ -> []
    end
  end

  defp raise!(d, ctx, why, fix) do
    Pyro.Dsl.Error.raise!(
      code: :template_type,
      module: ctx[:module],
      path: [:component, :template],
      location: Pyro.Dsl.Error.source_location(ctx[:file] || "nofile", d.line, d.column),
      why: why,
      fix: fix
    )
  end

  # The fields ------------------------------------------------------------------

  defp paths(%Directive{name: :get}, q, node, _collection?, _all, _ctx),
    do: Fields.paths(children(node), %{{:param, q.name} => {:record, []}})

  defp paths(%Directive{name: :read} = d, q, %Component{} = node, true, all, ctx) do
    hidden = Ash.hidden(d)
    roots = %{{:param, hidden} => :state}

    # The item slots get the rows: their `:let`.
    lets =
      for %SlotEntry{let: let} = s <- node.slots, name = let_name(let), name != nil, into: [] do
        {s, %{{:param, name} => {:record, []}}}
      end

    own =
      Fields.paths([%{node | slots: []}], roots) ++
        Enum.flat_map(lets, fn {s, r} -> Fields.paths([s], r) end) ++
        SolidLists.field_paths(node)

    wide =
      if q.name in Keyword.keys(Ash.template_wide(all)),
        do: Fields.paths(ctx.component.template, %{{:var, q.name} => :state}),
        else: []

    own ++ wide
  end

  defp paths(%Directive{name: :read}, q, node, _collection?, _all, _ctx),
    do: Fields.paths(children(node), %{{:param, q.name} => {:list, []}})

  defp children(%Component{} = c), do: c.children ++ c.slots
  defp children(node), do: node.children

  defp let_name(%Expr{quoted: {name, _, ctx}}) when is_atom(name) and is_atom(ctx), do: name
  defp let_name(name) when is_atom(name), do: name
  defp let_name(_), do: nil

  @doc """
  The TypeScript type of a template type as RPC sends it, with the names of
  the template's lowering (`b.batchNumber`): a record as the read loads it,
  or the result of a `:pm-call`.
  """
  def ts_type({:map, fields}),
    do:
      "{ " <>
        Enum.map_join(fields, "; ", fn
          {k, {:optional, t}} -> "#{Pyro.IR.Names.camel(k)}?: #{ts_type(t)}"
          {k, t} -> "#{Pyro.IR.Names.camel(k)}: #{ts_type(t)}"
        end) <> " }"

  def ts_type({:list, t}) do
    inner = ts_type(t)
    if String.contains?(inner, " | "), do: "(#{inner})[]", else: "#{inner}[]"
  end

  def ts_type({:optional, t}), do: "#{ts_type(t)} | undefined"

  def ts_type({:enum, values}),
    do: Enum.map_join(values, " | ", &Jason.encode!(Atom.to_string(&1)))

  def ts_type(t) when t in [:integer, :float], do: "number"
  def ts_type(:boolean), do: "boolean"
  def ts_type(:unknown), do: "unknown"
  # A decimal comes as a string (AshTypescript), so it keeps its precision.
  def ts_type(:decimal), do: "string"
  def ts_type(_string), do: "string"

  defp fields_ts(fields) do
    Enum.map_join(fields, ", ", fn
      %{} = m ->
        [{k, v}] = Map.to_list(m)
        "{ #{key(k)}: #{fields_ts(v)} }"

      name ->
        Jason.encode!(name)
    end)
    |> then(&"[#{&1}]")
  end

  defp key(name) do
    if Regex.match?(~r/^[A-Za-z_$][A-Za-z0-9_$]*$/, name), do: name, else: Jason.encode!(name)
  end

  # The options -----------------------------------------------------------------

  @doc false
  def filter_options(q, ctx) do
    parts =
      Enum.map(q.resolved.match, fn {path, value} ->
        nest(path, "{ #{op_key(:eq)}: #{value_ts(value, ctx)} }")
      end) ++
        if(q.where, do: [condition_ts(q.where, ctx)], else: [])

    case parts do
      [] -> []
      parts -> ["filter: () => pyroAllOf([#{Enum.join(parts, ", ")}])"]
    end
  end

  @doc false
  def input_options(q, ctx) do
    case q.resolved.input do
      [] ->
        []

      input ->
        [
          "input: () => ({ " <>
            Enum.map_join(input, ", ", fn {k, v} -> "#{key(k)}: #{value_ts(v, ctx)}" end) <> " })"
        ]
    end
  end

  # A read waits for the values it takes, and for its content to open: the
  # conditions of the `:if`s around it (a tab's panel, a closed section),
  # unless the node or the read has `:pm-preload`.
  @doc false
  def wait_options(d, q, ctx) do
    waits = Enum.map(Enum.uniq(q.resolved.waits), &"#{value_ts(&1, ctx)} !== undefined")

    case opens(d, ctx) ++ waits do
      [] -> []
      parts -> ["enabled: () => " <> Enum.join(parts, " && ")]
    end
  end

  defp opens(d, ctx) do
    case path_to(ctx.component.template, d) do
      nil -> []
      path -> if eager?(List.last(path)), do: [], else: conditions(path, ctx)
    end
  end

  defp conditions([{%If{condition: %Expr{typed: t} = c}, branch}, next | rest], ctx)
       when t != nil do
    rest_conditions = conditions([next | rest], ctx)

    cond do
      eager?(next) or found?(c) -> rest_conditions
      branch == :then -> ["(#{ctx.ts.(c)})" | rest_conditions]
      true -> ["!(#{ctx.ts.(c)})" | rest_conditions]
    end
  end

  defp conditions([%SlotEntry{condition: %Expr{typed: t} = c} = s | rest], ctx)
       when t != nil do
    if eager?(s),
      do: conditions(rest, ctx),
      else: ["(#{ctx.ts.(c)})" | conditions(rest, ctx)]
  end

  # A component that the caller opens (`open={...}`: a Section, a Popover,
  # a Drawer, a Dialog) closes its content, not its named slots.
  defp conditions([%Component{} = c, next | rest], ctx) do
    inner = conditions([next | rest], ctx)

    cond do
      is_struct(next, SlotEntry) or eager?(c) -> inner
      open = open_attr(c) -> ["(#{ctx.ts.(open)})" | inner]
      id = browser_popover_id(c) -> ["pyroPopoverOpened(#{ctx.ts.(id)})" | inner]
      true -> inner
    end
  end

  defp conditions([_ | rest], ctx), do: conditions(rest, ctx)
  defp conditions([], _ctx), do: []

  # A popover that the browser opens (a Popover without `open`, which a
  # button's `popovertarget` opens): its `id` (`id_of(:tests)`), by which
  # the runtime knows when it first opens (`popoverOpened`); nil for
  # another component.
  defp browser_popover_id(%Component{module: module, attrs: attrs}) do
    with true <- Pyro.Component.component?(module),
         %{toggles: %{toggles: toggles}} <- Pyro.Component.Info.ir(module),
         true <- Enum.any?(toggles, &(&1.kind == :popover)),
         %Attr{value: %Expr{typed: typed} = id} when typed != nil <-
           Enum.find(attrs, &(&1.name == "id")) do
      id
    else
      _ -> nil
    end
  end

  # The subtree of a get renders once its record is found; its reads wait
  # for the record already.
  defp found?(%Expr{source: source}),
    do: is_binary(source) and source =~ ~r/^get_l\d+_c\d+\.found$/

  # A read that fills a component with row expansions (a DataTable's
  # `<:expansion>`, with an `expand` event): the open rows are a value of the
  # component's `:pm-bind` (`table.open`, in the URL), so a read in an expansion
  # (once per row) runs when its row opens, or for every row with `:pm-preload`
  # on the `<:expansion>`.
  defp expand_options(%Component{module: module, slots: slots} = node, true) do
    with %SlotEntry{} = s <- Enum.find(slots, &(&1.name == :expansion)),
         true <- Pyro.Component.component?(module),
         true <- PyroManiac.Template.Ash.Lists.expands?(node, Pyro.Component.Info.ir(module)),
         as when as != nil <- as_const(node) do
      ["expand: { eager: #{eager?(s)}, open: () => #{as}.open.value() }"]
    else
      _ -> []
    end
  end

  defp expand_options(_node, _collection?), do: []

  defp as_const(%Component{ext: ext}) do
    case Enum.find(ext, &(&1.name == :bind)) do
      %Directive{value: name} when is_atom(name) -> SolidLists.const(name)
      _ -> nil
    end
  end

  defp expand_attr(%Component{} = node, d) do
    as = as_const(node)

    attr = %Attr{
      name: "on_expand",
      value: %Expr{
        typed: {:field, :any, {:helper, :any, :"#{as}.on", []}, :expand},
        source: "",
        line: d.line,
        column: d.column
      },
      line: d.line,
      column: d.column
    }

    if Enum.any?(node.attrs, &(&1.name == "on_expand")),
      do: node,
      else: %{node | attrs: node.attrs ++ [attr]}
  end

  # The boolean `open` that a template gives a component.
  defp open_attr(%Component{attrs: attrs}) do
    Enum.find_value(attrs, fn
      %Attr{name: "open", value: %Expr{typed: typed} = e} when typed != nil ->
        if Pyro.Template.Types.base(Pyro.Template.Types.type_of(typed)) == :boolean, do: e

      _ ->
        nil
    end)
  end

  defp eager?({%If{}, _}), do: false
  defp eager?(%{ext: ext}), do: Enum.any?(ext, &(&1.name == :preload))
  defp eager?(_node), do: false

  # The nodes from the template's root to the node that has `d` (the node
  # last); an `:if` is `{if, :then | :else}`.
  defp path_to(nodes, d) when is_list(nodes), do: Enum.find_value(nodes, &path_to(&1, d))

  defp path_to(%If{then: then, else: else_} = n, d) do
    case path_to(then, d) do
      nil -> with p when p != nil <- else_ && path_to(else_, d), do: [{n, :else} | p]
      p -> [{n, :then} | p]
    end
  end

  defp path_to(%Pyro.Template.For{body: body} = n, d),
    do: with(p when p != nil <- path_to(body, d), do: [n | p])

  defp path_to(%{ext: ext} = n, d) do
    if Enum.any?(ext, &(&1.name == d.name and &1.line == d.line and &1.column == d.column)),
      do: [n],
      else: with(p when p != nil <- path_to(inner(n), d), do: [n | p])
  end

  defp path_to(%Slot{children: children} = n, d),
    do: with(p when p != nil <- path_to(children, d), do: [n | p])

  defp path_to(_node, _d), do: nil

  defp inner(%Component{children: children, slots: slots}), do: children ++ slots
  defp inner(%Element{children: children}), do: children
  defp inner(%SlotEntry{children: children}), do: children
  defp inner(_node), do: []

  # A read whose rows hold links that open layers (`:pm-open-in="modal"`) is a
  # list of the layers: Previous and Next go through its rows.
  defp list_options(d, ctx) do
    linked? =
      Enum.any?(all_to(ctx), fn {to_d, node} ->
        match?(%Directive{}, from_read(to_d, node, ctx)) and from_read(to_d, node, ctx) == d
      end)

    module = if ctx[:module], do: inspect(ctx.module), else: "template"
    if linked?, do: [~s(list: #{Jason.encode!("#{module}:#{list_name(d, ctx)}")})], else: []
  end

  # The name of a list of layers in the URL: the read's own name
  # (`BreweryWeb.BatchesPage:batches`), which survives edits of the
  # template; a second read of that name adds its place (`batches-2`).
  defp list_name(%Directive{value: %Query{name: name}} = d, ctx) do
    same =
      for {%Directive{name: :read, value: %Query{name: ^name}} = r, _node} <-
            Extension.occurrences(ctx.component.template),
          do: {r.line, r.column}

    case Enum.find_index(same, &(&1 == {d.line, d.column})) do
      index when index in [nil, 0] -> Atom.to_string(name)
      index -> "#{name}-#{index + 1}"
    end
  end

  defp all_to(ctx) do
    # A chart's `:pm-to` (`value: :chart`) is in its aggregate.
    for {%Directive{extension: Ash, name: :to, value: %To{}} = d, node} <-
          Extension.occurrences(ctx.component.template),
        do: {d, node}
  end

  # The read of a link that opens a layer from a row: the link sits in an
  # item slot (`:let={b}`) of a component that a `:pm-read` fills, and gives the
  # row's id as a route param (`BatchPage(id: {b.id})`).
  defp from_read(%Directive{value: %To{} = to} = d, node, ctx) do
    with open when open in [:modal, :drawer] <- open_of(node),
         path when path != nil <- path_to(ctx.component.template, d),
         %Directive{} = read <-
           path
           |> Enum.reverse()
           |> Enum.chunk_every(2, 1, :discard)
           |> Enum.find_value(&row_read(&1, to)),
         false <- per_item?(read, ctx) do
      read
    else
      _ -> nil
    end
  end

  defp row_read([%SlotEntry{let: let}, %Component{ext: ext} = parent], to) do
    var = let_name(let)

    with true <- var != nil and id_param?(to, var),
         %Directive{} = read <- Enum.find(ext, &(&1.name == :read)),
         true <- Ash.fills_collection?(parent, read) do
      read
    else
      _ -> nil
    end
  end

  defp row_read(_pair, _to), do: nil

  defp open_of(node) do
    case Enum.find(node.ext, &(&1.name == :"open-in")) do
      %Directive{value: value} -> value
      nil -> :page
    end
  end

  defp id_param?(%To{params: params}, var) do
    Enum.any?(params, fn
      {_, {:hole, %Expr{typed: {:field, _, {:var, _, ^var}, :id}}, _}} ->
        true

      {_, {:hole, %Expr{quoted: {{:., _, [{^var, _, c}, :id]}, _, []}}, _}} when is_atom(c) ->
        true

      _ ->
        false
    end)
  end

  # `first`: sort texts before the read's own (a board's rank).
  defp read_options(q, ctx, first) do
    sort =
      case Enum.map(first, &Jason.encode!/1) ++ Enum.map(q.sort, &sort_ts(&1, ctx)) do
        [] ->
          []

        items ->
          ["sort: () => pyroSortInput([" <> Enum.join(items, ", ") <> "])"]
      end

    countable? = countable?(q.resolved.pagination)

    page =
      case q.page do
        nil ->
          []

        {:hole, e, _} ->
          ["page: () => pyroPageOf(#{SolidLists.page_ts(e, ctx) || ctx.ts.(e)}, #{countable?})"]

        {:size, n, _} ->
          ["pageSize: #{n}", "count: #{countable?}"]

        # `check` makes sure that the action paginates.
        {:limit, n, _} ->
          ["page: () => ({ limit: #{n} })"]
      end

    sort ++ page
  end

  defp get_options(q, _ctx),
    do: if(paginated?(q.resolved.pagination), do: ["page: () => ({ limit: 1 })"], else: [])

  defp paginated?(p), do: p not in [nil, false]
  defp countable?(p), do: paginated?(p) and p.countable not in [nil, false]

  @doc false
  # The runtime helpers (`anyOf`, `sortInput`, ...) that the generated code
  # calls by their aliases (`pyroAnyOf(...)`), to import.
  def helpers_in(text) do
    for name <- ~w(allOf anyOf sortInput pageOf popoverOpened),
        String.contains?(text, Pyro.IR.Names.pyro(name) <> "("),
        do: name
  end

  # Conditions ------------------------------------------------------------------

  @ops %{
    :== => :eq,
    :!= => :not_eq,
    :< => :less_than,
    :<= => :less_than_or_equal,
    :> => :greater_than,
    :>= => :greater_than_or_equal
  }

  defp op_key(op), do: Schema.client_name(op)

  @doc false
  def condition_ts({:and, cs}, ctx),
    do: "pyroAllOf([" <> Enum.map_join(cs, ", ", &condition_ts(&1, ctx)) <> "])"

  def condition_ts({:or, cs}, ctx),
    do: "pyroAnyOf([" <> Enum.map_join(cs, ", ", &condition_ts(&1, ctx)) <> "])"

  def condition_ts({:not, c}, ctx), do: "{ not: [#{condition_ts(c, ctx)}] }"

  def condition_ts({:cmp, op, path, {:lit, nil, _, _, _}}, _ctx),
    do: nest(path.client, "{ #{op_key(:is_nil)}: #{op == :==} }")

  def condition_ts({:cmp, op, path, value}, ctx),
    do: nest(path.client, "{ #{op_key(Map.fetch!(@ops, op))}: #{value_ts(value, ctx)} }")

  def condition_ts({:in, path, value, false}, ctx),
    do: nest(path.client, "{ in: #{value_ts(value, ctx)} }")

  def condition_ts({:in, path, value, true}, ctx),
    do: "{ not: [#{nest(path.client, "{ in: #{value_ts(value, ctx)} }")}] }"

  def condition_ts({:call, :is_nil, path, nil, _}, _ctx),
    do: nest(path.client, "{ #{op_key(:is_nil)}: true }")

  def condition_ts({:call, fun, path, value, _}, ctx),
    do: nest(path.client, "{ #{op_key(fun)}: #{value_ts(value, ctx)} }")

  def condition_ts({:filter, e, _}, ctx), do: SolidLists.filter_ts(e, ctx) || ctx.ts.(e)
  def condition_ts({:truthy, path}, _ctx), do: nest(path.client, "{ #{op_key(:eq)}: true }")

  # Ash's filter input of a calculation with arguments: `{ calc: { input:
  # {...}, eq: true } }`.
  def condition_ts({:calc, path, args, _}, ctx) do
    input =
      Enum.map_join(args, ", ", fn {name, value} ->
        "#{key(Schema.client_name(name))}: #{value_ts(value, ctx)}"
      end)

    nest(path.client, "{ input: { #{input} }, #{op_key(:eq)}: true }")
  end

  defp nest(client_path, inner) do
    client_path
    |> Enum.reverse()
    |> Enum.reduce(inner, fn name, acc -> "{ #{key(name)}: #{acc} }" end)
  end

  defp value_ts({:hole, e, _}, ctx), do: ctx.ts.(e)

  defp value_ts({:input, {name, :number}, _}, _ctx),
    do: "Number(input[#{Jason.encode!(Atom.to_string(name))}])"

  defp value_ts({:input, {name, _kind}, _}, _ctx),
    do: "input[#{Jason.encode!(Atom.to_string(name))}]"

  defp value_ts({:input, :number, _}, _ctx), do: "Number(input)"
  defp value_ts({:input, _, _}, _ctx), do: "input"
  defp value_ts({:lit, :atom, a, _, _}, _ctx), do: Jason.encode!(Atom.to_string(a))
  defp value_ts({:lit, nil, _, _, _}, _ctx), do: "null"
  defp value_ts({:lit, _, v, _, _}, _ctx), do: Jason.encode!(v)

  defp value_ts({:list, items, _}, ctx),
    do: "[" <> Enum.map_join(items, ", ", &value_ts(&1, ctx)) <> "]"

  defp value_ts({:key_of, typed, field}, ctx), do: "#{ctx.ts.(typed)}.#{field}"
  defp value_ts(typed, ctx) when is_tuple(typed), do: ctx.ts.(typed)

  # Ash's sort input: `+`/`-`, and `++` (ascending, nils first) and `--`
  # (descending, nils last) where the nils differ from the default.
  defp sort_ts({:hole, e, _} = item, ctx), do: SolidLists.sort_ts(item, ctx) || ctx.ts.(e)

  defp sort_ts({:field, path, dir, nils}, _ctx) do
    prefix =
      case {dir, nils} do
        {:asc, :first} -> "++"
        {:asc, _} -> ""
        {:desc, :last} -> "--"
        {:desc, _} -> "-"
      end

    Jason.encode!(prefix <> Enum.join(path.client, "."))
  end

  # Links -----------------------------------------------------------------------

  # The spec of `pyroManiacHref`: the route, the params, the values of the
  # target's components and the presentation, with `{"$": i}` for the i-th
  # value of the template.
  defp href_spec(%To{resolved: r}, open, from) do
    {params, values} =
      Enum.map_reduce(r.params, [], fn {name, value}, values ->
        {v, values} = spec_value(value, values)
        {{Atom.to_string(name), v}, values}
      end)

    # `[as, field, "eq" | "in", value]`: `?f[batch_id]=v`, or
    # `?f[stage][]=a&f[stage][]=b`.
    {with, values} =
      Enum.map_reduce(r.with, values, fn {as, {op, %{names: [field]}, value}}, values ->
        {v, values} = spec_value(value, values)
        {[Atom.to_string(as), Atom.to_string(field), Atom.to_string(op), v], values}
      end)

    # `modal` and `drawer` stack the target over the page (`layer=`); a link
    # in a list's rows also names the read, for Previous and Next.
    spec = %{
      "route" => r.route,
      "params" => Map.new(params),
      "with" => with,
      "open" => Atom.to_string(open)
    }

    {spec, values} =
      if from,
        do: {Map.put(spec, "from", %{"$" => length(values)}), [from | values]},
        else: {spec, values}

    {spec, Enum.reverse(values)}
  end

  defp spec_value({:hole, %Expr{typed: typed}, _}, values),
    do: {%{"$" => length(values)}, [typed | values]}

  defp spec_value({:lit, :atom, a, _, _}, values), do: {Atom.to_string(a), values}
  defp spec_value({:lit, _, v, _, _}, values), do: {v, values}

  defp spec_value({:list, items, _}, values) do
    Enum.map_reduce(items, values, &spec_value/2)
  end
end
