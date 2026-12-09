defmodule PyroManiac.Types do
  @moduledoc """
  The template types of Ash types (`Pyro.Template.Types`): what a `~PYRO`
  template reads from a resource.
  """
  @moduledoc group: "PyroManiac"

  alias Pyro.Template.Types

  @doc """
  The template type of an Ash type with its constraints, or `nil` for a type
  that a template cannot read. An array is a list of its items' type.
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

  def type(type, constraints) when is_atom(type) do
    cond do
      # A type of ash_localize: by its storage (`PyroManiac.Localize`).
      localized = PyroManiac.Localize.template_type(type, constraints) ->
        localized

      Code.ensure_loaded?(type) and function_exported?(type, :values, 0) and
          Ash.Type.NewType.new_type?(type) == false ->
        {:enum, type.values()}

      Code.ensure_loaded?(type) and Ash.Type.NewType.new_type?(type) ->
        type(Ash.Type.NewType.subtype_of(type), Ash.Type.NewType.constraints(type, constraints))

      true ->
        nil
    end
  end

  def type(_type, _constraints), do: nil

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
