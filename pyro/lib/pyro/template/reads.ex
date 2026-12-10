defmodule Pyro.Template.Reads do
  @moduledoc """
  The fields that a typed template reads of one binding: a prop
  (`{:var, :batch}`), a `:let` or loop variable (`{:param, :b}`) or a
  fragment's arg (`{:arg, :node}`). `Pyro.Template.Types.reads/3` is the
  public entry.

  A read is a path of field names from the binding: `{b.recipe.name}` reads
  `[:recipe, :name]`. The walk follows the value where it goes:

    * a `:for` over it (or over a field of it), `Enum.filter/2` and its kin:
      the loop variable is the items, so `:for={r <- rows}` and `{r.id}`
      read `[:id]` of `rows`;
    * a nested component's prop: what that component reads of its prop
      (`Pyro.Component.Info.reads/2`, from its IR or its manifest), after
      the path that is passed (`<StageProgress batch={b} />` reads what
      StageProgress reads of `batch`; `recipe={b.recipe}` reads
      `[:recipe | ...]`);
    * the slots of a nested component that get the items of a collection
      that it is passed (`<DataTable rows={batches}><:col :let={b}>`): `b`
      is an item of `batches`;
    * a fragment's arg (`<.row item={b} />`);
    * a default that reads no binding (`b.tests || []`): the value is the
      field's, as a `:for`'s list, a prop's value or a slot's items;
    * the typed holes of a node's directives
      (`Pyro.Template.Extension.holes/1`).

  A field that is used as a whole value (passed to a helper, compared,
  handed to a slot's caller) is read as a path of its own (`[:recipe]`).
  The binding itself used as a whole adds nothing.
  """

  alias Pyro.Component.Info
  alias Pyro.Template.{Attr, Component, Element, Expr, Extension, FragmentCall, If, Slot}

  @doc "See `Pyro.Template.Types.reads/3`."
  def reads(nodes, binding, opts \\ []) do
    st = %{
      component: Keyword.get(opts, :component) || (&default_ir/1),
      fragments: Keyword.get(opts, :fragments, %{}),
      presence: Keyword.get(opts, :presence, false),
      seen: []
    }

    paths =
      nodes
      |> List.wrap()
      |> walk(roots(binding), st)
      |> Enum.uniq()

    if Keyword.get(opts, :sorted, true), do: Enum.sort(paths), else: paths
  end

  defp roots({kind, name}) when kind in [:var, :param, :arg], do: %{{kind, name} => []}
  defp roots(name) when is_atom(name), do: %{{:var, name} => [], {:param, name} => []}

  defp default_ir(module) do
    if Pyro.Component.component?(module), do: Info.ir(module)
  end

  # Nodes -------------------------------------------------------------------------

  defp walk(nodes, aliases, st) when is_list(nodes),
    do: Enum.flat_map(nodes, &node(&1, aliases, st))

  defp node(%Expr{} = e, aliases, st), do: expr(e, aliases, st)

  defp node(%If{} = n, aliases, st) do
    expr(n.condition, aliases, st) ++
      node(n.then, aliases, st) ++ if(n.else, do: node(n.else, aliases, st), else: [])
  end

  defp node(%Pyro.Template.For{list: list} = n, aliases, st) when list != nil do
    {head, item} = list_item(list, aliases, st)
    aliases = rebind(aliases, n.var, item)
    aliases = if n.index, do: Map.delete(aliases, {:param, n.index}), else: aliases
    head ++ expr(n.key, aliases, st) ++ node(n.body, aliases, st)
  end

  defp node(%Pyro.Template.For{} = n, aliases, st) do
    aliases = Map.delete(aliases, {:param, n.var})
    expr(n.from, aliases, st) ++ expr(n.to, aliases, st) ++ node(n.body, aliases, st)
  end

  defp node(%Element{} = el, aliases, st) do
    Enum.flat_map(el.attrs, &attr(&1, aliases, st)) ++
      Enum.flat_map(el.on, fn {_, e} -> expr(e, aliases, st) end) ++
      expr(el.dynamic_tag, aliases, st) ++
      directives(el, aliases, st) ++ walk(el.children, aliases, st)
  end

  defp node(%Component{} = c, aliases, st) do
    ir = c.module && st.component.(c.module)

    passed =
      for %Attr{name: name, value: %Expr{typed: typed}} <- c.attrs,
          typed != nil,
          {:ok, path} <- [resolve(typed, aliases)],
          into: %{},
          do: {name, path}

    attrs =
      Enum.flat_map(c.attrs, fn
        %Attr{name: name, value: %Expr{}} = a ->
          case Map.fetch(passed, name) do
            {:ok, path} -> child_reads(ir, name, path, feeds_slot?(ir, name))
            :error -> attr(a, aliases, st)
          end

        _ ->
          []
      end)

    slots =
      Enum.flat_map(c.slots, fn s ->
        inner = rebind(aliases, s.let, item_of(ir, s.name, passed))

        Enum.flat_map(s.attrs, &attr(&1, aliases, st)) ++
          expr(s.condition, aliases, st) ++
          directives(s, aliases, st) ++ walk(s.children, inner, st)
      end)

    attrs ++
      Enum.flat_map(c.on, fn {_, e} -> expr(e, aliases, st) end) ++
      directives(c, aliases, st) ++ slots ++ walk(c.children, aliases, st)
  end

  defp node(%Slot{} = s, aliases, st) do
    expr(s.arg, aliases, st) ++ expr(s.entry, aliases, st) ++ walk(s.children, aliases, st)
  end

  defp node(%FragmentCall{name: name, attrs: attrs}, aliases, st) do
    # A fragment reads the props, and its own args.
    {args, rest} =
      Enum.reduce(attrs, {%{}, []}, fn
        %Attr{name: arg, value: %Expr{typed: typed}} = a, {args, rest} when typed != nil ->
          case resolve(typed, aliases) do
            {:ok, path} -> {Map.put(args, {:arg, String.to_atom(arg)}, path), rest}
            :error -> {args, rest ++ attr(a, aliases, st)}
          end

        _, acc ->
          acc
      end)

    inner = aliases |> Map.filter(fn {{kind, _}, _} -> kind == :var end) |> Map.merge(args)
    key = {name, inner}

    fragment =
      case Map.get(st.fragments, name) do
        %{nodes: nodes} -> nodes
        nodes when is_list(nodes) -> nodes
        nil -> []
      end

    if key in st.seen or inner == %{},
      do: rest,
      else: rest ++ walk(fragment, inner, %{st | seen: [key | st.seen]})
  end

  defp node(_node, _aliases, _st), do: []

  defp attr(%Attr{value: %Expr{} = e}, aliases, st), do: expr(e, aliases, st)
  defp attr(_attr, _aliases, _st), do: []

  # The typed holes of a node's directives (`:pm-to="Page(id: {b.id})"`).
  defp directives(node, aliases, st) do
    node
    |> Map.get(:ext, [])
    |> Enum.flat_map(&Extension.holes/1)
    |> Enum.flat_map(&expr(&1, aliases, st))
  end

  # A nested component's reads of its prop, after the passed path; a prop
  # that it reads no field of is a whole value, unless it hands the items to
  # a slot: the slot's `:let` reads them.
  defp child_reads(ir, name, path, feeds_slot?) do
    child =
      case ir do
        %{prop_reads: reads} -> Map.get(reads, String.to_atom(name), [])
        _ -> []
      end

    case {child, path} do
      {[], []} -> []
      {[], _path} when feeds_slot? -> []
      {[], path} -> [path]
      {child, path} -> Enum.map(child, &(path ++ &1))
    end
  end

  # Whether the prop `name` of a nested component gives its items to a
  # slot: a collection with item slots, or a list of the open map that a
  # slot gets.
  defp feeds_slot?(nil, _name), do: false

  defp feeds_slot?(ir, name) do
    collection? =
      Enum.any?(
        Map.get(ir, :collections, []),
        &(Atom.to_string(&1.name) == name and &1.item_slots != [])
      )

    collection? or open_list?(ir, name)
  end

  defp open_list?(%{open_map: open} = ir, name) when open != nil do
    Enum.any?(
      Map.get(ir, :props, []),
      &(Atom.to_string(&1.name) == name and list_of?(&1.type, open))
    ) and
      Enum.any?(Map.get(ir, :slots, []), &(unwrap(&1.arg) == open))
  end

  defp open_list?(_ir, _name), do: false

  # The path of the records that a slot's `:let` gets: the items of a
  # collection of the nested component that is passed one of ours.
  defp item_of(nil, _slot, _passed), do: :error

  defp item_of(ir, slot, passed) do
    collection =
      ir
      |> Map.get(:collections, [])
      |> Enum.find_value(fn c ->
        if slot in c.item_slots, do: passed_path(passed, c.name)
      end)

    collection || open_item_of(ir, slot, passed) || :error
  end

  # A slot whose arg is the component's open map gets the items of a list
  # prop of that map (`prop :rows, {:list, @row}` and `slot :col, arg:
  # @row`).
  defp open_item_of(%{open_map: open} = ir, slot, passed) when open != nil do
    arg = Enum.find_value(Map.get(ir, :slots, []), &(&1.name == slot && &1.arg))
    if unwrap(arg) == open, do: list_prop_path(ir, open, passed)
  end

  defp open_item_of(_ir, _slot, _passed), do: nil

  # The passed path of the list prop of `item`s.
  defp list_prop_path(ir, item, passed) do
    ir
    |> Map.get(:props, [])
    |> Enum.filter(&list_of?(&1.type, item))
    |> Enum.find_value(&passed_path(passed, &1.name))
  end

  defp list_of?(type, item) do
    case unwrap(type) do
      {:list, t} -> unwrap(t) == item
      _ -> false
    end
  end

  defp unwrap({:optional, t}), do: t
  defp unwrap(t), do: t

  defp passed_path(passed, name) do
    case Map.fetch(passed, Atom.to_string(name)) do
      {:ok, path} -> {:ok, path}
      :error -> nil
    end
  end

  defp rebind(aliases, nil, _item), do: aliases
  defp rebind(aliases, var, {:ok, path}), do: Map.put(aliases, {:param, var}, path)
  defp rebind(aliases, var, _item), do: Map.delete(aliases, {:param, var})

  # Expressions -------------------------------------------------------------------

  defp expr(nil, _aliases, _st), do: []
  defp expr(%Expr{typed: typed}, aliases, st), do: expr(typed, aliases, st)

  # With `presence: true`, `x != nil` (or `== nil`) asks whether a field is
  # there, not for the whole value: `{:present, path}`.
  defp expr({:op, :boolean, op, [value, {:lit, nil, nil}]}, aliases, %{presence: true} = st)
       when op in [:eq, :neq],
       do: presence(value, aliases, st)

  defp expr({:op, :boolean, op, [{:lit, nil, nil}, value]}, aliases, %{presence: true} = st)
       when op in [:eq, :neq],
       do: presence(value, aliases, st)

  defp expr(typed, aliases, st) when is_tuple(typed) do
    case resolve(typed, aliases) do
      {:ok, []} ->
        []

      {:ok, path} ->
        [path]

      :error ->
        inner(typed, aliases, st)
    end
  end

  defp expr(list, aliases, st) when is_list(list), do: Enum.flat_map(list, &expr(&1, aliases, st))
  defp expr(_other, _aliases, _st), do: []

  defp presence(value, aliases, st) do
    case resolve(value, aliases) do
      {:ok, []} -> []
      {:ok, path} -> [{:present, path}]
      :error -> expr(value, aliases, st)
    end
  end

  # `Enum.filter(rows, fn r -> r.done end)`: the function's parameter is
  # an item of the list.
  defp inner({:list_fun, _type, _fun, list, param, body}, aliases, st) do
    {head, item} = list_item(list, aliases, st)
    head ++ if(param, do: expr(body, rebind(aliases, param, item), st), else: [])
  end

  defp inner(typed, aliases, st),
    do: typed |> Tuple.to_list() |> Enum.flat_map(&expr(&1, aliases, st))

  # The reads of a list that is looped over, and the path of its items:
  # none and the list's path when it is a binding's, else what the list's
  # expression reads.
  defp list_item(list, aliases, st) do
    case resolve(list, aliases) do
      {:ok, path} -> {[], {:ok, path}}
      :error -> filtered_item(list, aliases, st)
    end
  end

  # `:for={r <- Enum.filter(rows, fn x -> ... end)}`: the items are those of
  # `rows`, and the function reads them too.
  defp filtered_item(%Expr{typed: typed}, aliases, st), do: filtered_item(typed, aliases, st)

  defp filtered_item({:list_fun, _type, :filter, list, param, body}, aliases, st) do
    {head, item} = list_item(list, aliases, st)
    fun = if param, do: expr(body, rebind(aliases, param, item), st), else: []
    {head ++ fun, item}
  end

  defp filtered_item(list, aliases, st), do: {expr(list, aliases, st), :error}

  # The path of a binding's field chain (`b.recipe.name`), or :error.
  defp resolve({kind, _type, name}, aliases) when kind in [:var, :param, :arg] and is_atom(name),
    do: Map.fetch(aliases, {kind, name})

  defp resolve({:field, _type, subject, key}, aliases) do
    with {:ok, path} <- resolve(subject, aliases), do: {:ok, path ++ [key]}
  end

  # A value with a default that reads no binding (`r.items || []`) is the
  # value: a list that may be missing is still the binding's list.
  defp resolve({:op, _type, :default, [value, default]}, aliases) do
    if binding_free?(default), do: resolve(value, aliases), else: :error
  end

  defp resolve(%Expr{typed: typed}, aliases), do: resolve(typed, aliases)
  defp resolve(_typed, _aliases), do: :error

  defp binding_free?({kind, _type, name}) when kind in [:var, :param, :arg] and is_atom(name),
    do: false

  defp binding_free?(t) when is_tuple(t), do: t |> Tuple.to_list() |> Enum.all?(&binding_free?/1)
  defp binding_free?(l) when is_list(l), do: Enum.all?(l, &binding_free?/1)
  defp binding_free?(_), do: true
end
