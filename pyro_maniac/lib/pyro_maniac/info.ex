defmodule PyroManiac.Info do
  @moduledoc """
  Helpers to introspect Ash resources for a UI: labels, field types and
  options, and the decorations.
  """

  alias PyroManiac.TypeInfer

  @doc """
  The decorations that the DSL accepts: `config :pyro_maniac, decorations:
  [...]` (compile time), else `default_decorations/0`. A renderer maps each
  one to a style.
  """

  def decorations, do: PyroManiac.Dsl.Type.decorations()

  @doc "The default decorations: `[:neutral, :info, :success, :warning, :danger]`."

  def default_decorations, do: PyroManiac.Dsl.Type.default_decorations()

  @doc """
  Returns the load required for the `default_label` field if it's a calculation or aggregate.

  Attributes are always selected, so they don't need explicit loading.
  Returns a list (empty or single-element) suitable for concatenating with other loads.
  """

  def default_label_load(resource) do
    field = PyroManiac.Resource.Info.default_label(resource)

    if field do
      cond do
        Ash.Resource.Info.calculation(resource, field) -> [field]
        Ash.Resource.Info.aggregate(resource, field) -> [field]
        true -> []
      end
    else
      []
    end
  end

  @doc """
  Returns the load required for the `default_label` field if it's a calculation, aggregate, or relationship.

  Returns a list (empty or single-element) suitable for concatenating with other loads.
  """

  def default_label_select(resource) do
    field = PyroManiac.Resource.Info.default_label(resource)
    if field, do: [field], else: []
  end

  @doc """
  Returns a human-readable display name for a record using the configured `default_label` field.

  Passes the value through `Presenter.present/2` to ensure proper rendering of
  all value types (dates, decimals, enums, etc.).
  """

  def display_name(nil, _default_label, _scope), do: ""

  def display_name(record, default_label, scope) do
    record
    |> Map.get(default_label)
    |> PyroManiac.Presenter.present(scope)
  end

  @doc """
  Resolve the input type for a resource field.

  Looks up the attribute or argument on the resource and infers the appropriate
  form input type. When `override_type` is `:default` or `nil`, the type is
  inferred from the Ash attribute. Otherwise the override is returned directly
  (with `:checkbox` promoted to `:checkbox_group` for array enums).
  """

  def resolve_field_type(resource, field_name, override_type \\ :default)

  def resolve_field_type(resource, field_name, type) when type in [:default, nil] do
    case field_info(resource, field_name) do
      nil -> :text
      attr_info -> TypeInfer.infer_input_type(nil, attr_info)
    end
  end

  def resolve_field_type(resource, field_name, :checkbox) do
    case field_info(resource, field_name) do
      nil -> :checkbox
      attr_info -> if TypeInfer.array_enum_type?(attr_info), do: :checkbox_group, else: :checkbox
    end
  end

  def resolve_field_type(_resource, _field_name, type), do: type

  @doc """
  Get enum options for a resource field (Ash enums + one_of constraints).

  Returns a list of `%{value:, label:, description:}` maps, or `nil` if the
  field is not an enum. The text of an `Ash.Type.Enum` value comes from the
  enum's `label/1` and `description/1` (the `values` option's `label` and
  `description`); see `PyroManiac.TypeInfer.closed_values/2`.
  """

  def enum_options_for(resource, field_name) do
    case field_info(resource, field_name) do
      nil -> nil
      attr_info -> TypeInfer.closed_values(attr_info.type, Map.get(attr_info, :constraints, []))
    end
  end

  @doc """
  Get attribute or argument info for a field on a resource.

  Checks attributes first, then falls back to all action arguments.
  """

  def field_info(resource, field_name) do
    case Ash.Resource.Info.attribute(resource, field_name) do
      %{} = attr -> attr
      nil -> find_argument(resource, field_name)
    end
  end

  @doc """
  Get attribute or argument info for a field on a specific action.
  """

  def action_field_info(resource, action_name, field_name) do
    case Ash.Resource.Info.attribute(resource, field_name) do
      %{} = attr ->
        attr

      nil ->
        case Ash.Resource.Info.action(resource, action_name) do
          %{arguments: args} -> Enum.find(args, &(&1.name == field_name))
          _ -> nil
        end
    end
  end

  @doc "Whether the field allows nil."

  def field_allow_nil?(resource, field_name) do
    case field_info(resource, field_name) do
      nil -> true
      info -> Map.get(info, :allow_nil?, true)
    end
  end

  @doc "Humanized label for a field."

  def field_label(field_name) when is_atom(field_name) do
    field_name |> Atom.to_string() |> field_label()
  end

  def field_label(field_name) when is_binary(field_name) do
    field_name
    |> String.split("_")
    |> Enum.map_join(" ", &String.capitalize/1)
  end

  defp find_argument(resource, field_name) do
    resource
    |> Ash.Resource.Info.actions()
    |> Enum.find_value(fn action ->
      Enum.find(action.arguments || [], &(&1.name == field_name))
    end)
  end

  def resource_by_path(resource, []), do: resource

  def resource_by_path(resource, [relationship | rest]) do
    case Ash.Resource.Info.field(resource, relationship) do
      nil ->
        raise ArgumentError,
              "field #{inspect(relationship)} not found on #{inspect(resource)} " <>
                "while resolving path #{inspect([relationship | rest])}"

      %Ash.Resource.Aggregate{} ->
        resource

      %Ash.Resource.Calculation{} ->
        resource

      %Ash.Resource.Attribute{} ->
        resource

      %Ash.Resource.Relationships.BelongsTo{destination: destination} ->
        resource_by_path(destination, rest)

      %Ash.Resource.Relationships.HasOne{destination: destination} ->
        resource_by_path(destination, rest)

      %Ash.Resource.Relationships.HasMany{destination: destination} ->
        resource_by_path(destination, rest)

      %Ash.Resource.Relationships.ManyToMany{destination: destination} ->
        resource_by_path(destination, rest)
    end
  end
end
