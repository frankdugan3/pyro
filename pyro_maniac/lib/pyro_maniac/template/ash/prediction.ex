defmodule PyroManiac.Template.Ash.Prediction do
  @moduledoc """
  What an update sets, from Ash's introspection of the action: the
  `prediction` of pyro-maniac-solid, whose optimistic change shows in the
  reads of the resource at once, until the action answers.

  - an accepted public attribute takes its input;
  - a public argument with the name of a public attribute sets it;
  - an input that the template binds to a field (`bound`: the input's
    client name to the field's; an event's `pm_run(...)` whose input takes the
    detail's `end` of a Calendar whose `:pm-visible-range` puts the end in
    `package_date`) sets that field;
  - `change set_attribute(:stage, :brewing)` (no `where`, a literal value)
    sets a fixed value.

  Everything else (a change of its own, a value of a function) shows when
  the action answers.

      iex> alias PyroManiac.Template.Ash.Prediction
      iex> Prediction.of(Brewery.Batch, :start_brewing)
      %{inputs: %{}, values: %{"status" => "brewing"}, labels: %{"status" => "Status"}}
      iex> Prediction.of(Brewery.Batch, :read)
      nil
  """

  alias PyroManiac.Template.Ash.Schema

  @doc """
  The prediction of the update `action` of `resource` (a name or the
  action): `%{inputs: %{input => field}, values: %{field => value}, labels:
  %{field => label}}` by client names, or nil when it predicts nothing (or
  the action is no update). `bound` maps more inputs to fields (client
  names), for the inputs that the action does not map itself.
  """
  def of(resource, action, bound \\ %{})

  def of(resource, name, bound) when is_atom(name),
    do: of(resource, Ash.Resource.Info.action(resource, name), bound)

  def of(resource, %{type: :update} = action, bound) do
    own = Map.new(accepted(resource, action) ++ arguments(resource, action))
    inputs = Map.merge(bound, own)
    values = Map.new(fixed(resource, action))

    if inputs == %{} and values == %{} do
      nil
    else
      fields = Enum.uniq(Map.values(inputs) ++ Map.keys(values))
      %{inputs: inputs, values: values, labels: Map.new(fields, &{&1, label(resource, &1)})}
    end
  end

  def of(_resource, _action, _bound), do: nil

  @doc """
  The prediction as the TypeScript of an option (`prediction: { ... }`), or
  nil; its labels are translated in the page's locale (`pyroManiacT`).
  """
  def ts(nil), do: nil

  def ts(%{inputs: inputs, values: values, labels: labels}) do
    labels =
      labels
      |> Enum.sort()
      |> Enum.map_join(", ", fn {field, label} ->
        "#{Jason.encode!(field)}: pyroManiacT(#{Jason.encode!(label)})"
      end)

    "{ inputs: #{encode(inputs)}, values: #{encode(values)}, labels: { #{labels} } }"
  end

  defp encode(map), do: map |> Enum.sort() |> Jason.OrderedObject.new() |> Jason.encode!()

  defp accepted(resource, action) do
    for name <- action.accept || [],
        public_attribute(resource, name),
        do: {Schema.client(resource, name), Schema.client(resource, name)}
  end

  defp arguments(resource, action) do
    for %{public?: true, name: name} <- action.arguments,
        public_attribute(resource, name),
        do: {Schema.client_name(name), Schema.client(resource, name)}
  end

  defp fixed(resource, action) do
    for %Ash.Resource.Change{change: {Ash.Resource.Change.SetAttribute, opts}, where: []} <-
          action.changes,
        not Keyword.get(opts, :new?, false),
        public_attribute(resource, opts[:attribute]),
        {:ok, value} <- [literal(opts[:value])],
        do: {Schema.client(resource, opts[:attribute]), value}
  end

  defp literal(value) when is_boolean(value) or is_nil(value), do: {:ok, value}
  defp literal(value) when is_atom(value), do: {:ok, Atom.to_string(value)}
  defp literal(value) when is_binary(value) or is_number(value), do: {:ok, value}
  defp literal(_value), do: :error

  defp public_attribute(resource, name) do
    match?(%{public?: true}, Ash.Resource.Info.attribute(resource, name))
  end

  defp label(resource, client) do
    resource
    |> Ash.Resource.Info.public_attributes()
    |> Enum.find(&(Schema.client(resource, &1.name) == client))
    |> case do
      %{name: name} -> PyroManiac.Template.Ash.Actions.label(name)
      nil -> client
    end
  end
end
