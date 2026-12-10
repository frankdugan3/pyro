defmodule PyroManiac.Template.Ash.Fields do
  @moduledoc """
  The fields that a read loads: what the typed template reads of its
  records, by Pyro's reads (`Pyro.Template.Types.reads/3`), and the paths
  of the read's `load` clause.

  The reads follow `:for`s (over to-many relationships too), a
  component's item slots (`:let`), `x || default`, and the per-prop reads
  of nested components (`"reads"` in a manifest), so a read that renders
  `<StageProgress batch={b} />` loads what StageProgress reads of `batch`.

  A value that the template passes on opaquely (a record handed to code
  that Pyro cannot see through) is read whole: its public attributes. A
  field read whole and by paths loads the whole and the paths. A test of
  whether a field is there (`x != nil`) loads it whole only when the
  template reads nothing of it. The primary key is always loaded.
  """

  alias Pyro.Template.{SlotEntry, Types}
  alias PyroManiac.Template.Ash.Schema

  @doc """
  The paths (lists of field names) that `nodes` read from the roots,
  `%{ref_key => root}` with `ref_key` `{:param, name}` or `{:var, name}`
  and `root` `{:record, base}`, `{:list, base}` or `:state` (a read's state,
  whose `rows` is the list), in the order of the template. Pyro's reads
  (`Pyro.Template.Types.reads/3`) follow each root.
  """
  def paths(nodes, roots) do
    nodes = Enum.flat_map(List.wrap(nodes), &expand/1)

    roots
    |> Enum.flat_map(fn {binding, root} ->
      nodes
      |> Types.reads(binding, sorted: false, presence: true)
      |> Enum.flat_map(&from_root(&1, root))
    end)
    |> present()
    |> Enum.uniq()
  end

  # An item slot of the read's component is read with its `:let` as a root.
  defp expand(%SlotEntry{} = s),
    do: [s.condition | Enum.map(s.attrs, & &1.value)] ++ s.children

  defp expand(node), do: [node]

  defp from_root({:present, path}, root),
    do: Enum.map(from_root(path, root), &{:present, &1})

  defp from_root(path, {kind, base}) when kind in [:record, :list], do: [base ++ path]

  # A read's state: its `rows` are the records.
  defp from_root([:rows | rest], :state), do: [rest]
  defp from_root(_path, :state), do: []

  # A test of whether a field is there (`x != nil`) loads it: the fields
  # that the template reads of it, or the whole field when it reads none.
  defp present(paths) do
    Enum.flat_map(paths, fn
      {:present, []} ->
        []

      {:present, path} ->
        n = length(path)

        if Enum.any?(paths, &(is_list(&1) and length(&1) > n and Enum.take(&1, n) == path)),
          do: [],
          else: [path]

      path ->
        [path]
    end)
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
        {k, narrow(t, with_whole(Map.fetch!(groups, k), fn -> whole(t) end))}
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
  @doc false
  def embedded_resource(resource, name) do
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
  defp inner_paths(dest, rests),
    do:
      with_whole(rests, fn ->
        Enum.map(Ash.Resource.Info.public_attributes(dest), &[&1.name])
      end)

  # The paths under a field: those that it reads, and the paths of `whole`
  # with them when the field is read whole too (`[]`), or only those of
  # `whole` when it reads none. A read whole needs the whole value, so it
  # wins over the fields that other uses read.
  defp with_whole(rests, whole) do
    deeper = Enum.reject(rests, &(&1 == []))
    if deeper == [] or [] in rests, do: Enum.uniq(whole.() ++ deeper), else: deeper
  end

  @doc false
  def public_field?(resource, name) do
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
