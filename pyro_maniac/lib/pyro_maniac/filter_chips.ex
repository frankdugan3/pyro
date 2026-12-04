defmodule PyroManiac.FilterChips do
  @moduledoc """
  The active filters of a viewer as chips: "Supplier: Malt Masters ×". A
  chip of a relationship filter (the foreign key of a `belongs_to`, or the
  primary key of a related record) shows the label of the record, not its
  ID, and links to it with the `link_to` of its column.

  The filter is an Ash filter input (the filter of the viewer): a map of
  fields, with operator maps, relationship maps, and `and`, `or`, `not`.
  Each predicate of the top-level conjunction is a chip. An `or` or a `not`
  is one chip of kind `:group`.

      chips = PyroManiac.FilterChips.chips(columns, Brewery.Ingredient, %{"supplier_id" => %{"eq" => id}})
      chips = PyroManiac.FilterChips.load_labels(chips, actor: actor)
      filter = PyroManiac.FilterChips.remove(chips, hd(chips).id)

  The renderer removes a chip with a `patch` to the filter of `remove/2`.
  """
  @moduledoc group: "PyroManiac"

  defmodule Chip do
    @moduledoc """
    One chip.

    - `id`: the position of the chip, for `PyroManiac.FilterChips.remove/2`.
    - `kind`: `:predicate`, or `:group` for an `or`, a `not`, or an unknown
      field.
    - `path`: the path of the field. `operator`: the Ash operator (`:eq`,
      `:in`, ...). `value`: the value of the filter.
    - `label`: the label of the field (the label of its column, else the
      path), or
      "Custom filter" for a group: a msgid (`PyroManiac.Gettext`), which the
      renderer translates.
    - `record`: `{resource, ids}` when the value is the ID of records.
      `value_label`: their labels, after `load_labels/2`.
    - `link_to`: the link of the records: the `link_to` of the column (any
      term of the renderer), or `nil`.
    - `filter`: the filter input of the chip alone.
    """
    @moduledoc group: "PyroManiac"

    defstruct [
      :id,
      :path,
      :operator,
      :value,
      :label,
      :value_label,
      :record,
      :link_to,
      :filter,
      kind: :predicate
    ]

    @type t :: %__MODULE__{}
  end

  @boolean_keys ~w(and or not)

  @doc """
  The chips of a filter input on `resource`. `columns` (a list, or `nil`)
  gives the labels and the links of the chips: each column is a map with
  `source` (a field or a path), and the optional `label` (a string) and
  `link_to` (any term of the renderer).
  """

  def chips(_columns, _resource, nil), do: []

  def chips(columns, resource, filter) when is_map(filter) do
    filter
    |> conjuncts()
    |> Enum.flat_map(&fragment_chips(&1, columns, resource))
    |> Enum.with_index()
    |> Enum.map(fn {chip, index} -> %{chip | id: index} end)
  end

  # The fragments of the top-level conjunction: one map for each key, and
  # each item of `and`.
  defp conjuncts(filter) do
    filter
    |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
    |> Enum.flat_map(fn {key, value} ->
      if to_string(key) == "and" and is_list(value),
        do: Enum.flat_map(value, &conjuncts/1),
        else: [%{key => value}]
    end)
  end

  defp fragment_chips(fragment, columns, resource) do
    [{key, value}] = Map.to_list(fragment)

    if to_string(key) in @boolean_keys,
      do: [group_chip(fragment)],
      else: field_chips(resource, [], [key], value, columns)
  end

  # `keys` are the keys of the filter input from the top (atoms or strings,
  # as given), so the filter of a chip has the same keys.
  # The name is resolved on the resource, not with `String.to_existing_atom/1`:
  # the atom of a field does not exist before its module is loaded.
  defp field_chips(resource, prefix, keys, value, columns) do
    case field_name(resource, List.last(keys)) do
      nil ->
        [group_chip(nest(keys, value))]

      name ->
        name_chips(resource, prefix ++ [name], keys, value, columns)
    end
  end

  defp field_name(resource, key) when is_atom(key) or is_binary(key) do
    case Ash.Resource.Info.field(resource, key) do
      %{name: name} -> name
      nil -> nil
    end
  end

  defp field_name(_resource, _key), do: nil

  defp name_chips(resource, path, keys, value, columns) do
    name = List.last(path)

    cond do
      (relationship = Ash.Resource.Info.relationship(resource, name)) && is_map(value) ->
        Enum.flat_map(value, fn {key, nested} ->
          field_chips(relationship.destination, path, keys ++ [key], nested, columns)
        end)

      Ash.Resource.Info.field(resource, name) && is_map(value) ->
        Enum.map(value, &operator_chip(&1, resource, path, keys, columns))

      Ash.Resource.Info.field(resource, name) ->
        [predicate_chip(resource, path, :eq, value, columns, nest(keys, value))]

      true ->
        [group_chip(nest(keys, value))]
    end
  end

  defp operator_chip({operator, operand}, resource, path, keys, columns) do
    filter = nest(keys, %{operator => operand})
    predicate_chip(resource, path, to_operator(operator), operand, columns, filter)
  end

  defp predicate_chip(resource, path, operator, value, columns, filter) do
    {record, column} = record_and_column(resource, path, operator, value, columns)

    %Chip{
      path: path,
      operator: operator,
      value: value,
      label: chip_label(column, path),
      record: record,
      link_to: chip_link(record, column),
      filter: filter
    }
  end

  # The value is the ID of records: the foreign key of a `belongs_to`, or the
  # primary key of a related record.
  defp record_and_column(resource, path, operator, value, columns)
       when operator in [:eq, :in] and not is_nil(value) do
    name = List.last(path)
    prefix = Enum.drop(path, -1)
    ids = List.wrap(value)

    record =
      case belongs_to_for(resource, name) do
        %{destination: destination, name: relationship} ->
          {destination, prefix ++ [relationship]}

        nil ->
          if prefix != [] and Ash.Resource.Info.primary_key(resource) == [name],
            do: {resource, prefix},
            else: nil
      end

    case record do
      nil -> {nil, column_for(columns, path, nil)}
      {destination, record_path} -> {{destination, ids}, column_for(columns, path, record_path)}
    end
  end

  defp record_and_column(_resource, path, _operator, _value, columns),
    do: {nil, column_for(columns, path, nil)}

  # The column of the path; for a record, also a column of the relationship
  # or of a field of the related record (for example `[:supplier, :name]`).
  defp column_for(nil, _path, _record_path), do: nil

  defp column_for(columns, path, record_path) when is_list(columns) do
    Enum.find(columns, &(source(&1) == path)) ||
      (record_path &&
         (Enum.find(columns, &(source(&1) == record_path)) ||
            Enum.find(columns, &List.starts_with?(source(&1), record_path))))
  end

  defp source(column), do: column |> Map.get(:source) |> List.wrap()

  # The link of the records of a chip: the `link_to` of the column.
  defp chip_link({_destination, _ids}, column), do: column && Map.get(column, :link_to)

  defp chip_link(nil, _column), do: nil

  defp chip_label(%{label: label}, _path) when is_binary(label) and label != "", do: label

  defp chip_label(_column, path), do: Enum.map_join(path, " ", &PyroManiac.Info.field_label/1)

  defp group_chip(fragment), do: %Chip{kind: :group, label: "Custom filter", filter: fragment}

  defp belongs_to_for(resource, name) do
    Enum.find(
      Ash.Resource.Info.relationships(resource),
      &match?(%Ash.Resource.Relationships.BelongsTo{source_attribute: ^name}, &1)
    )
  end

  defp nest(keys, leaf) do
    keys
    |> Enum.reverse()
    |> Enum.reduce(leaf, fn key, acc -> %{key => acc} end)
  end

  defp to_operator(operator) when is_atom(operator), do: operator
  defp to_operator(operator) when is_binary(operator), do: to_existing_atom(operator)

  @doc """
  The filter input without the chip `id`: the filters of the other chips,
  joined with `and`. `%{}` without a chip.
  """

  def remove(chips, id) do
    case for(%Chip{id: chip_id, filter: filter} <- chips, chip_id != id, do: filter) do
      [] -> %{}
      [filter] -> filter
      filters -> %{"and" => filters}
    end
  end

  @doc """
  Sets the `value_label` of each chip with a `record`: the `default_label`
  of the records, read with the primary read action of the destination and
  the options (`actor`, `tenant`, `authorize?`). One read for each resource.
  A record that the actor cannot read keeps its ID as the label.
  """

  def load_labels(chips, opts \\ []) do
    labels =
      chips
      |> Enum.flat_map(fn
        %Chip{record: {resource, ids}} -> Enum.map(ids, &{resource, &1})
        _ -> []
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn {resource, ids} ->
        {resource, read_labels(resource, Enum.uniq(ids), opts)}
      end)

    Enum.map(chips, fn
      %Chip{record: {resource, ids}} = chip ->
        resource_labels = Map.get(labels, resource, %{})

        %{
          chip
          | value_label:
              Enum.map_join(ids, ", ", &Map.get(resource_labels, to_string(&1), to_string(&1)))
        }

      chip ->
        chip
    end)
  end

  defp read_labels(resource, ids, opts) do
    with [key] <- Ash.Resource.Info.primary_key(resource),
         %{name: action} <- Ash.Resource.Info.primary_action(resource, :read),
         {:ok, records} <-
           resource
           |> Ash.Query.for_read(action, %{}, Keyword.take(opts, [:actor, :tenant]))
           |> Ash.Query.filter_input(%{key => %{"in" => ids}})
           |> Ash.Query.load(PyroManiac.Info.default_label_load(resource))
           |> Ash.read(Keyword.take(opts, [:actor, :tenant, :authorize?])) do
      Map.new(records, fn record ->
        {to_string(Map.get(record, key)), PyroManiac.Resource.Info.record_label(resource, record)}
      end)
    else
      _ -> %{}
    end
  end

  defp to_existing_atom(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> nil
  end
end
