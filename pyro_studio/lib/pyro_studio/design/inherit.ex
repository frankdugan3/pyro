defmodule Pyro.Studio.Design.Inherit do
  @moduledoc """
  A design that extends another (`"extends"`, `Pyro.Design.Extend`), on the
  design page: the page shows the effective design (the base merged with
  the extension) and marks what each value's origin is; its edits change
  only the extension.

  A value is `:inherited` (only the base has it), `:overridden` (the base
  has it and the extension changes it) or `:own` (only the extension has
  it). Paths are paths of the effective design; `locate/2` finds the value
  in the extension and in the base by the merge rules: lists of named
  entries merge by `name`, any other list replaces the base's.

  Editing an inherited value writes an override into the extension:
  `materialize/2` adds the objects, and the named entries (`{"name": ...}`)
  that lead to it. Removing an inherited key writes `null`; `reset/2`
  removes an override, so the base's value applies again.
  """

  @compile {:no_warn_undefined, [Pyro.Design, Pyro.Design.Extend, Pyro.Dsl.Error]}

  alias Jason.OrderedObject
  alias Pyro.Studio.Design
  alias Pyro.Studio.Design.Schema

  @enforce_keys [:own, :base, :effective, :extends, :from]
  defstruct @enforce_keys

  @doc """
  The design that `own` (a decoded draft) extends, merged with its own
  bases: `{:ok, %{data:, from:}}`, `{:ok, nil}` when it extends none, or
  `{:error, message}`. `source` is the absolute path of the draft's file;
  `extends` is relative to it.
  """
  def base(%OrderedObject{} = own, source) do
    case own["extends"] do
      nil ->
        {:ok, nil}

      name when is_binary(name) ->
        path = Pyro.Design.Extend.path(name, source)

        with {:ok, text} <- read(path),
             {:ok, data} <- Pyro.Design.decode(text, path),
             {:ok, merged, _layers} <- Pyro.Design.Extend.resolve(data, path, text) do
          {:ok, %{data: merged, from: path}}
        else
          {:error, message} when is_binary(message) -> {:error, message}
          {:error, opts} -> {:error, opts |> Pyro.Dsl.Error.build() |> Exception.message()}
        end

      other ->
        {:error, "`extends` is the name of a package or a path, not #{inspect(other)}."}
    end
  end

  def base(_own, _source), do: {:ok, nil}

  defp read(path) do
    case File.read(path) do
      {:ok, text} -> {:ok, text}
      {:error, _} -> {:error, "The design extends #{path}, which cannot be read."}
    end
  end

  @doc "The extension `own` over the merged base `base`."
  def new(%OrderedObject{} = own, %{data: base, from: from}) do
    %__MODULE__{
      own: own,
      base: base,
      effective: Pyro.Design.Extend.merge(base, own),
      extends: own["extends"],
      from: from
    }
  end

  @doc """
  Where the value at `path` of the effective design comes from:
  `:inherited`, `:overridden` or `:own`. Nil without a base.
  """
  def origin(nil, _path), do: nil

  def origin(%__MODULE__{} = inherit, path) do
    {own_path, base_path} = locate(inherit, path)
    own? = own_path != nil and Schema.get(inherit.own, own_path) != nil
    base? = base_path != nil and Schema.get(inherit.base, base_path) != nil

    cond do
      own? and base? -> :overridden
      own? -> :own
      true -> :inherited
    end
  end

  @doc """
  The path of the value at `path` (of the effective design) in the
  extension and in the base: `{own_path, base_path}`, each nil when that
  design has no place for it.
  """
  def locate(%__MODULE__{} = inherit, path),
    do: locate(inherit.effective, inherit.own, inherit.base, path, [], [])

  defp locate(_eff, _own, _base, [], own_path, base_path), do: {own_path, base_path}

  defp locate(eff, own, base, [key | rest], own_path, base_path) when is_binary(key) do
    locate(
      get(eff, key),
      get(own, key),
      get(base, key),
      rest,
      own_path && own_path ++ [key],
      base_path && base_path ++ [key]
    )
  end

  defp locate(eff, own, base, [i | rest], own_path, base_path) when is_integer(i) do
    item = at(eff, i)
    {oi, bi} = indexes(item, i, own, base)

    locate(
      item,
      at(own, oi),
      at(base, bi),
      rest,
      own_path && oi && own_path ++ [oi],
      base_path && bi && base_path ++ [bi]
    )
  end

  # The index of an effective list's item `i` in the extension's list and
  # in the base's list, by the merge rules.
  defp indexes(item, i, own, base) do
    cond do
      merged_by_name?(own, base) -> {find_name(own, item), find_name(base, item)}
      is_list(own) -> {i, nil}
      true -> {nil, i}
    end
  end

  @doc """
  Makes a place in the extension for the value at `path` of the effective
  design. Returns `{own, own_path}`: an inherited entry of a named list
  gets an entry with its name, an inherited list of other values is copied.
  """
  def materialize(%__MODULE__{} = inherit, path),
    do: materialize(inherit.own, [], inherit.effective, inherit.own, inherit.base, path)

  defp materialize(root, own_path, _eff, _own, _base, []), do: {root, own_path}

  defp materialize(root, own_path, eff, own, base, [key | rest]) when is_binary(key),
    do: materialize(root, own_path ++ [key], get(eff, key), get(own, key), get(base, key), rest)

  defp materialize(root, own_path, eff, own, base, [i | rest]) when is_integer(i) do
    item = at(eff, i)

    {root, list, oi, base_item} =
      cond do
        named_item?(item) and named?(base) and (own == nil or named?(own)) ->
          list = own || []

          case find_name(list, item) do
            nil ->
              list = list ++ [Schema.object(name: item["name"])]
              {Design.put_at(root, own_path, list), list, length(list) - 1, by_name(base, item)}

            j ->
              {root, list, j, by_name(base, item)}
          end

        is_list(own) ->
          {root, own, i, nil}

        true ->
          {Design.put_at(root, own_path, eff), eff, i, nil}
      end

    materialize(root, own_path ++ [oi], item, Enum.at(list, oi), base_item, rest)
  end

  # Edits ---------------------------------------------------------------------

  @doc "Sets the value at `path` from the params of its input, in the extension."
  def set(%__MODULE__{} = inherit, path, params) do
    if renames_inherited?(inherit, path) do
      {:error, :inherited_name}
    else
      {own, own_path} = materialize(inherit, path)
      Design.set(own, own_path, params)
    end
  end

  # The name of an entry that the base has: renaming it in the extension
  # would add an entry instead.
  defp renames_inherited?(inherit, path) do
    with {[_ | _] = entry, ["name"]} <- Enum.split(path, -1),
         true <- is_integer(List.last(entry)) do
      {_own_path, base_path} = locate(inherit, entry)
      base_path != nil and Schema.get(inherit.base, base_path) != nil
    else
      _ -> false
    end
  end

  @doc """
  Adds an item to the list at `path`, or the entry `key` to the map at
  `path`, in the extension. The new item's name is unique in the effective
  list.
  """
  def add(%__MODULE__{} = inherit, path, key) do
    with {:ok, effective} <- Design.add(inherit.effective, path, key) do
      {own, own_path} = materialize(inherit, path)
      {_own_path, base_path} = locate(inherit, path)
      base_list = base_path && Schema.get(inherit.base, base_path)

      case Schema.get(effective, path) do
        list when is_list(list) ->
          item = List.last(list)

          case Schema.get(own, own_path) do
            own_list when is_list(own_list) ->
              {:ok, Design.put_at(own, own_path, own_list ++ [item])}

            nil ->
              if named?(base_list) and named_item?(item),
                do: {:ok, Design.put_at(own, own_path, [item])},
                else: {:ok, Design.put_at(own, own_path, list)}
          end

        %OrderedObject{} = map ->
          key = String.trim(key)
          {:ok, Design.put_at(own, own_path ++ [key], map[key])}
      end
    end
  end

  @doc """
  Removes the value at `path` from the effective design: an own value is
  deleted, an inherited key is set to `null`. An entry of a named list that
  the base has cannot be removed.
  """
  def remove(%__MODULE__{} = inherit, path) do
    case origin(inherit, path) do
      :own ->
        {own_path, _} = locate(inherit, path)
        {:ok, delete(inherit, own_path)}

      _inherited ->
        {parent, [last]} = Enum.split(path, -1)

        cond do
          is_binary(last) ->
            {own, own_path} = materialize(inherit, path)
            {:ok, Design.put_at(own, own_path, nil)}

          by_name_list?(inherit, parent) ->
            {:error, :inherited_item}

          true ->
            {own, own_path} = materialize(inherit, path)
            Design.remove(own, own_path)
        end
    end
  end

  @doc "Removes the extension's override of the value at `path`, so the base's applies."
  def reset(%__MODULE__{} = inherit, path) do
    case origin(inherit, path) do
      :overridden ->
        {own_path, _} = locate(inherit, path)
        {:ok, delete(inherit, own_path)}

      _ ->
        {:ok, inherit.own}
    end
  end

  @doc """
  Moves an item of the list at `path`. A list that merges with the base's
  by name keeps the base's order, so its items do not move.
  """
  def move(%__MODULE__{} = inherit, path, from, to) do
    if by_name_list?(inherit, path) do
      {:error, :inherited_order}
    else
      {own, own_path} = materialize(inherit, path)

      own =
        if Schema.get(own, own_path) == nil,
          do: Design.put_at(own, own_path, Schema.get(inherit.effective, path)),
          else: own

      Design.move(own, own_path, from, to)
    end
  end

  # The list at `path` merges with the base's by name (or is the base's).
  defp by_name_list?(inherit, path) do
    {own_path, base_path} = locate(inherit, path)
    own = own_path && Schema.get(inherit.own, own_path)
    base = base_path && Schema.get(inherit.base, base_path)
    named?(base) and (own == nil or named?(own))
  end

  # Deletes the extension's value at `own_path`. An extension list that
  # becomes empty would replace the base's list, so it goes too.
  defp delete(inherit, own_path) do
    own = Design.delete_at(inherit.own, own_path)

    with {parent, [i]} when is_integer(i) <- Enum.split(own_path, -1),
         [] <- Schema.get(own, parent) do
      Design.delete_at(own, parent)
    else
      _ -> own
    end
  end

  # Helpers -------------------------------------------------------------------

  defp get(%OrderedObject{} = object, key), do: object[key]
  defp get(_value, _key), do: nil

  defp at(list, i) when is_list(list) and is_integer(i), do: Enum.at(list, i)
  defp at(_list, _i), do: nil

  defp merged_by_name?(own, base), do: named?(own) and named?(base)

  # As `Pyro.Design.Extend` decides that a list merges by name.
  defp named?(list) when is_list(list) and list != [], do: Enum.all?(list, &named_item?/1)
  defp named?(_list), do: false

  defp named_item?(%OrderedObject{} = item), do: is_binary(item["name"])
  defp named_item?(_item), do: false

  defp find_name(list, %OrderedObject{} = item) when is_list(list),
    do: Enum.find_index(list, &(named_item?(&1) and &1["name"] == item["name"]))

  defp find_name(_list, _item), do: nil

  defp by_name(list, item) do
    case find_name(list, item) do
      nil -> nil
      i -> Enum.at(list, i)
    end
  end
end
