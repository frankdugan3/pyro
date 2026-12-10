defmodule PyroManiac.Types do
  @moduledoc """
  The template types of Ash types (`Pyro.Template.Types`): what a `~PYRO`
  template reads from a resource.
  """
  @moduledoc group: "PyroManiac"

  alias Pyro.Template.Types

  @scalar_storage [
    Ash.Type.String,
    Ash.Type.Integer,
    Ash.Type.Float,
    Ash.Type.Decimal,
    Ash.Type.Boolean,
    Ash.Type.UUID,
    Ash.Type.Date,
    Ash.Type.Time,
    Ash.Type.UtcDatetime,
    Ash.Type.UtcDatetimeUsec,
    Ash.Type.NaiveDatetime
  ]

  @doc """
  The template type of an Ash type with its constraints, or `nil` for a type
  that a template cannot read. An array is a list of its items' type.

  An embedded resource is a map of its readable fields
  (`record_fields/1`), marked with its resource as a record is
  (`PyroManiac.Template.Ash.Schema.marker/0`). A map, a struct or a keyword
  list with `fields` constraints is a map of those fields, when the
  template can read each of them. A type of the app's own is the type of
  its storage when that is a plain value (a decimal, a string, a date).
  """
  def type(type, constraints \\ [])

  def type({:array, inner}, constraints) do
    case type(inner, Keyword.get(constraints, :items, [])) do
      nil -> nil
      t -> {:list, Types.base(t)}
    end
  end

  def type(Ash.Type.String, _), do: :string
  def type(Ash.Type.CiString, _), do: :string
  def type(Ash.Type.Integer, _), do: :integer
  def type(Ash.Type.Float, _), do: :float
  def type(Ash.Type.Decimal, _), do: :decimal
  def type(Ash.Type.Boolean, _), do: :boolean
  def type(Ash.Type.UUID, _), do: :id
  def type(Ash.Type.UUIDv7, _), do: :id

  def type(type, _)
      when type in [
             Ash.Type.Date,
             Ash.Type.Time,
             Ash.Type.UtcDatetime,
             Ash.Type.UtcDatetimeUsec,
             Ash.Type.DateTime,
             Ash.Type.NaiveDatetime
           ],
      do: :string

  def type(Ash.Type.Atom, constraints) do
    case constraints[:one_of] do
      [_ | _] = values -> {:enum, values}
      _ -> nil
    end
  end

  def type(map, constraints)
      when map in [Ash.Type.Map, Ash.Type.Keyword, Ash.Type.Struct] do
    case {constraints[:fields], constraints[:instance_of]} do
      {[_ | _] = fields, _} -> fields_type(fields)
      {_, resource} when is_atom(resource) and not is_nil(resource) -> type(resource, [])
      _ -> nil
    end
  end

  # A type of ash_localize is typed by its storage (`PyroManiac.Localize`).
  def type(type, constraints) when is_atom(type),
    do:
      PyroManiac.Localize.template_type(type, constraints) ||
        (Code.ensure_loaded?(type) && module_type(type, constraints)) || nil

  def type(_type, _constraints), do: nil

  defp module_type(type, constraints) do
    cond do
      Ash.Type.embedded_type?(type) ->
        embedded_type(type)

      Ash.Type.NewType.new_type?(type) ->
        type(Ash.Type.NewType.subtype_of(type), Ash.Type.NewType.constraints(type, constraints))

      function_exported?(type, :values, 0) ->
        {:enum, type.values()}

      storage = scalar_storage(type, constraints) ->
        type(storage, [])

      true ->
        nil
    end
  end

  # Ash rejects an embedded resource in itself, so the fields end.
  defp embedded_type(resource),
    do:
      {:map,
       record_fields(resource) ++
         [{PyroManiac.Template.Ash.Schema.marker(), {:enum, [resource]}}]}

  defp fields_type(fields) do
    typed =
      for {name, opts} <- fields do
        t = type(Ash.Type.get_type(opts[:type]), opts[:constraints] || [])
        {name, t, Keyword.get(opts, :allow_nil?, true)}
      end

    if Enum.all?(typed, &elem(&1, 1)),
      do:
        {:map,
         Enum.map(typed, fn
           {name, t, true} -> {name, {:optional, t}}
           {name, t, false} -> {name, t}
         end)},
      else: nil
  end

  # The Ash type of the storage of a type of the app's own, when it is a
  # plain value, or nil.
  defp scalar_storage(type, constraints) do
    with true <- Ash.Type.ash_type?(type),
         storage when is_atom(storage) <- safe_storage_type(type, constraints),
         ash when ash in @scalar_storage <- Ash.Type.get_type(storage) do
      ash
    else
      _ -> nil
    end
  end

  defp safe_storage_type(type, constraints) do
    type.storage_type(constraints)
  rescue
    _ -> nil
  end

  @doc """
  The fields of `resource` that a template reads, `[{name, type}]`: its
  public attributes, calculations and aggregates of a known type. A name
  with `!` is left out. A name with `?` is in when the TypeScript client
  names it as Pyro's emitters do (`overdue?` is `isOverdue`,
  `Pyro.IR.Names.camel/1`), which is the client name that PyroManiac gives
  it unless the resource's `typescript field_names` gives another.
  """
  def record_fields(resource) do
    fields =
      Ash.Resource.Info.public_attributes(resource) ++
        Ash.Resource.Info.public_calculations(resource) ++
        Ash.Resource.Info.public_aggregates(resource)

    for field <- fields,
        name = Atom.to_string(field.name),
        not String.ends_with?(name, "!"),
        not String.ends_with?(name, "?") or question_named?(resource, field.name),
        t = field_type(resource, field),
        t != nil,
        do: {field.name, t}
  end

  # A resource without AshTypescript has no client to name the field.
  defp question_named?(resource, name) do
    if AshTypescript.Resource in Spark.extensions(resource),
      do:
        PyroManiac.Template.Ash.Schema.client(resource, name) ==
          Pyro.IR.Names.camel(name),
      else: true
  end

  defp field_type(_resource, %Ash.Resource.Aggregate{kind: :count}), do: :integer

  # The type of an aggregate of a field (`first`, `max`, `list`) is the
  # field's, which only the resource resolves.
  defp field_type(resource, %Ash.Resource.Aggregate{} = aggregate) do
    {type, constraints} =
      case aggregate.type do
        nil ->
          case Ash.Resource.Info.aggregate_type(resource, aggregate) do
            {:ok, type} -> {type, aggregate.constraints || []}
            _ -> {nil, []}
          end

        type ->
          {type, aggregate.constraints || []}
      end

    case type && type(type, constraints) do
      nil -> nil
      t -> {:optional, t}
    end
  end

  defp field_type(_resource, field) do
    case type(field.type, field.constraints || []) do
      nil -> nil
      t -> if Map.get(field, :allow_nil?, true), do: {:optional, t}, else: t
    end
  end

  @doc "The type of the value at `path` of `resource` (a relationship path ending in a field), or `nil`."
  def path_type(resource, [name]) do
    Enum.find_value(record_fields(resource), fn
      {^name, t} -> t
      _ -> nil
    end)
  end

  def path_type(resource, [name | rest]) do
    case Ash.Resource.Info.relationship(resource, name) do
      %{cardinality: :one, destination: destination} ->
        case path_type(destination, rest) do
          nil -> nil
          t -> {:optional, Types.base(t)}
        end

      _ ->
        nil
    end
  end

  def path_type(_resource, _path), do: nil
end
