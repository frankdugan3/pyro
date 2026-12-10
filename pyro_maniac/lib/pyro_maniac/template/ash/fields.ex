defmodule PyroManiac.Template.Ash.Fields do
  @moduledoc """
  The fields that a read loads, inferred from what the typed template
  reads from its records (`{:field, type, subject, key}` chains):

    * on a component, its rows through the component's item slots
      (`:let`), `:for`s over the rows, and what the component itself
      declares it reads of each row (`component_reads/2`);
    * on an element, the `:for`s over the list in its subtree;
    * of a get, the record in its subtree;

  through `:for`s over to-many relationships too (`:for={t <- b.tests}`).
  A path that ends at a relationship (a record passed whole) loads the
  relationship's public attributes. The primary key is always loaded.

  `component_reads/2` gives the paths that a nested component reads of a
  record passed in a prop: Pyro's per-prop reads of the component
  (`"reads"` in a manifest), so a read that renders `<StageProgress
  batch={b} />` loads what StageProgress reads of `batch`.
  """

  alias Pyro.Template.{Attr, Component, Expr, For, SlotEntry}
  alias PyroManiac.Template.Ash.Schema

  @doc """
  The paths (lists of field names) that `nodes` read from the roots,
  `%{ref_key => root}` with `ref_key` `{:param, name}` or `{:var, name}`
  and `root` `{:record, base}`, `{:list, base}` or `:state` (a read's state,
  whose `rows` is the list).
  """
  def paths(nodes, roots), do: nodes |> walk(roots, []) |> Enum.reverse() |> Enum.uniq()

  @doc """
  The paths that the component `module` reads of a value passed in `prop`,
  through the components it passes the value on to
  (`Pyro.Component.Info.reads/2`): `[[:stage], [:recipe, :name]]`. Empty
  when Pyro does not know the component.
  """
  def component_reads(module, prop) do
    if module && Pyro.Component.component?(module),
      do: Pyro.Component.Info.reads(module, prop),
      else: []
  end

  # The walk --------------------------------------------------------------------

  defp walk(%For{list: list, var: var, body: body} = f, roots, acc) when not is_nil(list) do
    acc = walk([f.key, f.from, f.to], roots, acc)

    case list_root(list, roots) do
      {:list, base} ->
        roots = Map.put(roots, {:param, var_name(var)}, {:record, base})
        walk(body, roots, acc)

      _ ->
        walk(body, roots, walk(list, roots, acc))
    end
  end

  defp walk(%Component{module: module} = c, roots, acc) do
    passed =
      for %Attr{name: name, value: %Expr{typed: typed}} <- c.attrs,
          typed != nil,
          base <- passed(resolve(chain(typed), roots)),
          path <- component_reads(module, String.to_atom(name)),
          do: base ++ path

    walk(Map.from_struct(c), roots, passed ++ acc)
  end

  defp walk(%SlotEntry{} = s, roots, acc), do: walk(Map.from_struct(s), roots, acc)

  defp walk({:field, _, subject, _} = t, roots, acc) do
    case resolve(chain(t), roots) do
      {:record, path} -> [path | acc]
      {:list, _} -> acc
      _ -> walk(subject, roots, acc)
    end
  end

  defp walk(%_{} = s, roots, acc), do: walk(Map.from_struct(s), roots, acc)
  defp walk(%{} = m, roots, acc), do: Enum.reduce(Map.values(m), acc, &walk(&1, roots, &2))
  defp walk(l, roots, acc) when is_list(l), do: Enum.reduce(l, acc, &walk(&1, roots, &2))
  defp walk(t, roots, acc) when is_tuple(t), do: walk(Tuple.to_list(t), roots, acc)
  defp walk(_, _roots, acc), do: acc

  defp passed({:record, path}), do: [path]
  defp passed({:list, base}), do: [base]
  defp passed(_), do: []

  defp var_name(%Expr{quoted: {name, _, ctx}}) when is_atom(name) and is_atom(ctx), do: name
  defp var_name({name, _, ctx}) when is_atom(name) and is_atom(ctx), do: name
  defp var_name(name) when is_atom(name), do: name
  defp var_name(_), do: nil

  # A `:for`'s list as a root: the rows of a read, or a to-many
  # relationship of a record (`b.quality_tests`).
  defp list_root(%Expr{typed: typed}, roots), do: list_root(typed, roots)

  # A list field that may be nil, with a default: `r.readings || []`.
  defp list_root({:op, _type, :default, [list, _default]}, roots), do: list_root(list, roots)

  defp list_root(typed, roots) do
    case resolve(chain(typed), roots) do
      {:record, path} -> if list_type?(typed), do: {:list, path}
      other -> other
    end
  end

  defp list_type?({:field, type, _, _}), do: list_type?(type)
  defp list_type?({:optional, t}), do: list_type?(t)
  defp list_type?({:list, _}), do: true
  defp list_type?(_), do: false

  # `{root_key, keys}` of a chain of fields from a variable, or nil.
  defp chain({:field, _, subject, key}) do
    case chain(subject) do
      {root, keys} -> {root, keys ++ [key]}
      nil -> nil
    end
  end

  defp chain({:param, _, name}), do: {{:param, name}, []}
  defp chain({:var, _, name}), do: {{:var, name}, []}
  defp chain(_), do: nil

  # What a chain is: `{:record, path}` (a path of a record), `{:list, base}`
  # (a list of records at `base`), or nil.
  defp resolve(nil, _roots), do: nil

  defp resolve({root, keys}, roots) do
    case {Map.get(roots, root), keys} do
      {nil, _} -> nil
      {:state, [:rows]} -> {:list, []}
      {:state, _} -> nil
      {{:list, base}, []} -> {:list, base}
      {{:list, _}, _} -> nil
      {{:record, base}, keys} -> {:record, base ++ keys}
    end
  end

  @doc """
  The paths of `paths` as an AshTypescript field selection of `resource`
  (`["id", "batchNumber", %{"recipe" => ["id", "name"]}]`), with the
  client names. Names that are not public fields are left out.
  """
  def selection(resource, paths) do
    pk = Ash.Resource.Info.primary_key(resource)
    order = Enum.uniq(pk ++ Enum.map(Enum.reject(paths, &(&1 == [])), &hd/1))
    groups = Enum.group_by(Enum.reject(paths, &(&1 == [])), &hd/1, &tl/1)

    order
    |> Enum.flat_map(&select(resource, &1, Map.get(groups, &1, [])))
    |> Enum.uniq()
  end

  @doc """
  The template type of a record of `resource` as a read of `paths` gives
  it: `Schema.record_type/1` with only the fields of the paths and the
  primary key of each record (which `selection/2` always loads), without
  the marker. A path that ends at a relationship (a record passed whole)
  has the relationship's public attributes, as `selection/2` loads them.
  A public field that a template cannot read (a map, an INET address)
  but that a column or an input loads is `{:optional, :unknown}`, so the
  generated code that reads it type-checks.
  """
  def record_type(resource, paths), do: narrow(Schema.record_type(resource), paths)

  defp narrow({:list, t}, paths), do: {:list, narrow(t, paths)}
  defp narrow({:optional, t}, paths), do: {:optional, narrow(t, paths)}

  defp narrow({:map, fields} = type, paths) do
    resource = Schema.resource_of(type)
    pk = if resource, do: Enum.map(Ash.Resource.Info.primary_key(resource), &[&1]), else: []
    groups = Enum.group_by(Enum.reject(pk ++ paths, &(&1 == [])), &hd/1, &tl/1)

    known =
      for {k, t} <- fields, Map.has_key?(groups, k) do
        rests = Enum.reject(Map.fetch!(groups, k), &(&1 == []))
        {k, narrow(t, if(rests == [], do: whole(t), else: rests))}
      end

    unknown =
      for {k, rests} <- groups,
          Enum.all?(rests, &(&1 == [])),
          not Keyword.has_key?(fields, k),
          resource != nil and loaded_field?(resource, k),
          do: {k, {:optional, :unknown}}

    {:map, known ++ unknown}
  end

  defp narrow(t, _paths), do: t

  defp loaded_field?(resource, name),
    do:
      (Ash.Resource.Info.public_attribute(resource, name) ||
         Ash.Resource.Info.public_calculation(resource, name) ||
         Ash.Resource.Info.public_aggregate(resource, name)) != nil

  # The paths of a record passed whole: its public attributes.
  defp whole({:list, t}), do: whole(t)
  defp whole({:optional, t}), do: whole(t)

  defp whole(type) do
    case Schema.resource_of(type) do
      nil -> []
      resource -> Enum.map(Ash.Resource.Info.public_attributes(resource), &[&1.name])
    end
  end

  @doc """
  The labels of `paths` (`Schema.label_field/1`): for each record whose
  `label` the paths read, the client name of the field it reads, `"$"` at
  the record and nested by relationship (`%{"$" => "batchNumber",
  "recipe" => %{"$" => "name"}}`). Empty when no path reads a label.
  """
  def labels(resource, paths) do
    groups = Enum.group_by(Enum.reject(paths, &(&1 == [])), &hd/1, &tl/1)

    Enum.reduce(groups, %{}, fn
      {:label, _}, acc ->
        case Schema.label_field(resource) do
          nil -> acc
          field -> Map.put(acc, "$", Schema.client(resource, field))
        end

      {name, rests}, acc ->
        with %{destination: dest} <- Ash.Resource.Info.public_relationship(resource, name),
             inner when inner != %{} <- labels(dest, rests) do
          Map.put(acc, Schema.client(resource, name), inner)
        else
          _ -> acc
        end
    end)
  end

  defp select(resource, :label, _rests) do
    case Schema.label_field(resource) do
      nil -> if public_field?(resource, :label), do: [Schema.client(resource, :label)], else: []
      # A nullable `label` field of its own is its label: selecting it again would loop.
      :label -> [Schema.client(resource, :label)]
      field -> select(resource, field, [])
    end
  end

  defp select(resource, name, rests) do
    client = Schema.client(resource, name)

    case Ash.Resource.Info.public_relationship(resource, name) do
      %{destination: dest} ->
        [%{client => selection(dest, inner_paths(dest, rests))}]

      nil ->
        cond do
          embedded = embedded_resource(resource, name) ->
            [%{client => selection(embedded, inner_paths(embedded, rests))}]

          fields = typed_map_fields(resource, name) ->
            [%{client => fields}]

          public_field?(resource, name) ->
            [client]

          true ->
            []
        end
    end
  end

  # The embedded resource of a public attribute (or of the items of a list
  # attribute), whose fields a read selects as a relationship's.
  defp embedded_resource(resource, name) do
    case Ash.Resource.Info.public_attribute(resource, name) do
      %{type: type, constraints: constraints} -> embedded_of(type, constraints || [])
      nil -> nil
    end
  end

  defp embedded_of({:array, inner}, constraints),
    do: embedded_of(inner, Keyword.get(constraints, :items, []))

  defp embedded_of(Ash.Type.Struct, constraints), do: embedded_of(constraints[:instance_of], [])

  defp embedded_of(type, _constraints) when is_atom(type) and not is_nil(type) do
    if Code.ensure_loaded?(type) and Ash.Type.embedded_type?(type), do: type
  end

  defp embedded_of(_type, _constraints), do: nil

  # The selection of a public attribute that is a map with `fields`
  # constraints (AshTypescript selects the fields of a typed map), or nil.
  defp typed_map_fields(resource, name) do
    case Ash.Resource.Info.public_attribute(resource, name) do
      %{type: type, constraints: constraints} ->
        case PyroManiac.Template.Ash.Call.fields(type, constraints || []) do
          [_ | _] = fields -> fields
          _ -> nil
        end

      nil ->
        nil
    end
  end

  # A relationship read whole loads its public attributes.
  defp inner_paths(dest, rests) do
    case Enum.reject(rests, &(&1 == [])) do
      [] -> Enum.map(Ash.Resource.Info.public_attributes(dest), &[&1.name])
      deeper -> deeper
    end
  end

  defp public_field?(resource, name) do
    Ash.Resource.Info.public_attribute(resource, name) != nil or
      Ash.Resource.Info.public_calculation(resource, name) != nil or
      Ash.Resource.Info.public_aggregate(resource, name) != nil
  end

  @doc """
  The paths of `paths` that the resource's `expose` of the action does not
  allow to load (`loads`), each a list of names. A relationship read whole
  is allowed when its relationship is.
  """
  def not_exposed(resource, loads, paths) do
    for path <- paths,
        path != [],
        known?(resource, path),
        not Schema.in_list?(loads, path),
        do: path
  end

  defp known?(resource, [name]),
    do:
      public_field?(resource, name) or
        Ash.Resource.Info.public_relationship(resource, name) != nil

  defp known?(resource, [name | rest]) do
    case Ash.Resource.Info.public_relationship(resource, name) do
      %{destination: d} -> known?(d, rest)
      nil -> false
    end
  end
end
