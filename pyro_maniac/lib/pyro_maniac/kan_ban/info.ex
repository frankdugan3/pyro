defmodule PyroManiac.KanBan.Info do
  @moduledoc """
  Introspection helpers for the `PyroManiac.KanBan` extension.
  """

  alias PyroManiac.KanBan.Lane

  @doc """
  The `lane` entity of the board, with the actions of dynamic lanes
  resolved, or `nil` without the `PyroManiac.KanBan` extension.
  """

  def lane(resource) do
    resource
    |> Spark.Dsl.Extension.get_entities([:kan_ban])
    |> Enum.find(&match?(%Lane{}, &1))
  end

  @doc "Returns the lane (group_by) field for the kanban board: the name of the `lane`."

  def lane!(resource) do
    case lane(resource) do
      %Lane{name: name} -> name
      nil -> raise "Resource #{inspect(resource)} does not have the PyroManiac.KanBan extension"
    end
  end

  @doc "Returns the priority field for card ordering."

  def priority!(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:kan_ban], :priority) ||
      raise "Resource #{inspect(resource)} does not have the PyroManiac.KanBan extension"
  end

  @doc "Returns the kanban move action name."

  def move_action!(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:kan_ban], :move_action) ||
      raise "Resource #{inspect(resource)} does not have the PyroManiac.KanBan extension"
  end

  @doc "Returns the kanban read action name."

  def read_action!(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:kan_ban], :read_action) ||
      raise "Resource #{inspect(resource)} does not have the PyroManiac.KanBan extension"
  end

  @doc "Returns the per-lane card limit."

  def per_lane(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:kan_ban], :per_lane, 20)
  end

  @doc "The fields that the board may show as rows (swimlanes): `rows` of `kan_ban`."

  def rows(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:kan_ban], :rows, [])
  end

  @doc "Returns whether lane counts are enabled."

  def count?(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:kan_ban], :count?, false)
  end

  @doc """
  The `belongs_to` of dynamic lanes (the `lane` is a relationship), or
  `nil` (static lanes: the `lane` is an attribute).
  """

  def lane_relationship(resource) do
    case Ash.Resource.Info.relationship(resource, lane!(resource)) do
      %Ash.Resource.Relationships.BelongsTo{} = relationship -> relationship
      _other -> nil
    end
  end

  @doc "Whether the lanes are dynamic: the records of the destination of a `belongs_to`."

  def dynamic_lanes?(resource), do: not is_nil(lane_relationship(resource))

  @doc """
  The attribute that groups the cards: the `lane` attribute, or the foreign
  key of a `belongs_to` lane. The cards are ordered in each value of it.
  """

  def lane_attribute!(resource) do
    case lane_relationship(resource) do
      %{source_attribute: attribute} -> attribute
      nil -> lane!(resource)
    end
  end

  @doc "The resource of dynamic lanes, or `nil`."

  def lane_resource(resource) do
    case lane_relationship(resource) do
      %{destination: destination} -> destination
      nil -> nil
    end
  end

  @doc """
  The read action of dynamic lanes: the `read_action` of the `lane`, else
  the primary read action of the lane resource. `nil` for static lanes.
  """

  def lane_read_action(resource) do
    if dynamic_lanes?(resource), do: lane(resource).read_action
  end

  @doc """
  The action of dynamic lanes that adds (`:create`), edits (`:update`),
  deletes (`:destroy`), or moves (`:move`) a lane: the action of the
  `lane`, else the primary action of that type of the lane resource (for
  `:move`, the move action of the ordered lane resource). `nil` when it is
  turned off (`false`), when the lane resource has no such action, or for
  static lanes.
  """

  def lane_action(resource, type) when type in [:create, :update, :destroy, :move] do
    if dynamic_lanes?(resource), do: Map.fetch!(lane(resource), :"#{type}_action")
  end

  @doc """
  Whether the board manages dynamic lanes: it adds, edits, or deletes
  them (`lane_action/2` is not `nil` for `:create`, `:update`, or
  `:destroy`). Moving a lane is `lane_action(resource, :move)`.
  """

  def manage_lanes?(resource),
    do: Enum.any?([:create, :update, :destroy], &lane_action(resource, &1))

  @doc """
  The order of dynamic lanes, an Ash sort input: the `sort` of the `lane`,
  else the rank of the lane resource when it is ordered, else `nil`.
  """

  def lane_sort(resource) do
    with destination when not is_nil(destination) <- lane_resource(resource) do
      lane(resource).sort ||
        case PyroManiac.Ordering.Info.ordering(destination) do
          %{attribute: attribute} -> Atom.to_string(attribute)
          nil -> nil
        end
    end
  end

  @doc """
  The limit of cards of the lane `value` of a board (a work-in-progress
  limit), or `nil`: for static lanes the `limits` of the `lane`; for
  dynamic lanes the `limit` attribute of the lane's record
  (`PyroManiac.KanBan.Lanes`), read without authorization (the limit is
  the board's, whoever moves the card).
  """

  def lane_limit(resource, value) do
    case lane_resource(resource) do
      nil -> static_limit(lane(resource).limits, value)
      destination -> record_limit(destination, value)
    end
  end

  defp static_limit(limits, value),
    do:
      Enum.find_value(limits, fn {k, limit} -> if to_string(k) == to_string(value), do: limit end)

  defp record_limit(destination, value) do
    with attribute when not is_nil(attribute) <-
           PyroManiac.KanBan.Lanes.limit_attribute(destination),
         {:ok, record} <- Ash.get(destination, value, authorize?: false) do
      Map.get(record, attribute)
    else
      _ -> nil
    end
  end

  @doc """
  The lanes of a board, in order: `%{value:, label:, record:, limit:}`
  (`limit`: `lane_limit/2`). Static
  lanes are the values of the `lane` attribute (`record: nil`). Dynamic
  lanes are the records of the lane read action, for the options (`actor`,
  `tenant`, `authorize?`, and `query`: a query of the lane resource to
  start from, for example the lanes of one project); `value` is the
  primary key, and `label` the record label (`PyroManiac.Resource`), else
  its `name`.

  A board shows the lane "No lane" (`value: nil`) too when the foreign key
  of a dynamic lane can be `nil` and a card has none.
  """

  def lanes(resource, opts \\ []) do
    case lane_resource(resource) do
      nil -> {:ok, static_lanes(resource)}
      destination -> dynamic_lanes(resource, destination, opts)
    end
  end

  defp static_lanes(resource) do
    attribute = Ash.Resource.Info.attribute(resource, lane!(resource))

    attribute
    |> values()
    |> Enum.map(
      &%{
        value: &1,
        label: value_label(attribute.type, &1),
        record: nil,
        limit: lane_limit(resource, &1)
      }
    )
  end

  # `function_exported?/3` is false for a module that is not loaded yet.
  defp values(%{type: type, constraints: constraints}) do
    cond do
      Keyword.has_key?(constraints, :one_of) -> constraints[:one_of]
      Code.ensure_loaded?(type) and function_exported?(type, :values, 0) -> type.values()
      true -> []
    end
  end

  defp value_label(type, value) do
    if Code.ensure_loaded?(type) and function_exported?(type, :label, 1) and type.label(value),
      do: type.label(value),
      else: value |> to_string() |> String.replace("_", " ") |> String.capitalize()
  end

  defp dynamic_lanes(resource, destination, opts) do
    [key] = Ash.Resource.Info.primary_key(destination)
    query = Keyword.get(opts, :query, Ash.Query.new(destination))
    limit = PyroManiac.KanBan.Lanes.limit_attribute(destination)

    query =
      case lane_sort(resource) do
        nil -> query
        sort -> Ash.Query.sort_input(query, sort)
      end

    with {:ok, records} <-
           query
           |> Ash.Query.for_read(
             lane_read_action(resource),
             %{},
             Keyword.take(opts, [:actor, :tenant])
           )
           |> Ash.Query.load(label_load(destination))
           |> Ash.read(Keyword.take(opts, [:actor, :tenant, :authorize?])) do
      {:ok,
       Enum.map(
         records,
         &%{
           value: Map.get(&1, key),
           label: record_label(destination, &1),
           record: &1,
           limit: limit && Map.get(&1, limit)
         }
       )}
    end
  end

  defp label_load(destination) do
    if PyroManiac.Resource in Spark.extensions(destination),
      do: PyroManiac.Info.default_label_load(destination),
      else: []
  end

  defp record_label(destination, record) do
    if PyroManiac.Resource in Spark.extensions(destination),
      do: PyroManiac.Resource.Info.record_label(destination, record),
      else: to_string(Map.get(record, :name) || Map.get(record, :id))
  end

  @doc "Returns true if the resource has the PyroManiac.KanBan extension."

  def has_kanban?(resource) do
    not is_nil(lane(resource))
  end
end
