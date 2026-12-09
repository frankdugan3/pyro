defmodule PyroManiac.Resource.Transformers.AddConflictCheck do
  @moduledoc false

  # `conflicts version: :version` (`PyroManiac.Resource.Conflicts`): each
  # update action increases the version and checks `expected_version`
  # (`PyroManiac.Resource.Changes.CheckVersion`); each exposed update takes
  # the argument.

  use Spark.Dsl.Transformer

  alias Ash.Resource.Builder
  alias PyroManiac.Resource.{Conflicts, Expose}
  alias Spark.Dsl.Transformer

  @impl true
  def after?(Ash.Resource.Transformers.DefaultAccept), do: true
  # The move actions of a board and of an ordering are updates that check the version too.
  def after?(PyroManiac.KanBan.Transformers.Setup), do: true
  def after?(PyroManiac.Ordering.Transformers.Setup), do: true
  def after?(_), do: false

  @impl true
  def before?(PyroManiac.Resource.Transformers.AddBulkActions), do: true
  def before?(_), do: false

  @impl true
  def transform(dsl) do
    entities = Transformer.get_entities(dsl, [:pyro_maniac])

    case for(%Conflicts{version: v} <- entities, do: v) do
      [] ->
        {:ok, dsl}

      [version | _] ->
        exposed = for %Expose{name: names} <- entities, name <- List.wrap(names), do: name
        with_version(dsl, version, exposed)
    end
  end

  defp with_version(dsl, version, exposed) do
    case Ash.Resource.Info.attribute(dsl, version) do
      %{type: Ash.Type.Integer} ->
        add(dsl, version, exposed)

      _ ->
        {:error,
         Spark.Error.DslError.exception(
           module: Transformer.get_persisted(dsl, :module),
           path: [:pyro_maniac, :conflicts],
           message:
             "`conflicts version: #{inspect(version)}` needs an integer attribute `#{version}`: `attribute #{inspect(version)}, :integer, default: 1, allow_nil?: false, public?: true`."
         )}
    end
  end

  defp add(dsl, version, exposed) do
    with {:ok, change} <-
           Builder.build_action_change(
             {PyroManiac.Resource.Changes.CheckVersion, attribute: version}
           ),
         {:ok, argument} <-
           Builder.build_action_argument(:expected_version, :integer,
             allow_nil?: true,
             public?: true,
             description: "The version of the record when its form was opened."
           ) do
      dsl =
        dsl
        |> Transformer.get_entities([:actions])
        |> Enum.filter(&match?(%Ash.Resource.Actions.Update{}, &1))
        |> Enum.reduce(dsl, fn action, dsl ->
          Transformer.replace_entity(
            dsl,
            [:actions],
            %{
              action
              | arguments: arguments(action, exposed, argument),
                changes: action.changes ++ [change]
            },
            &(&1.name == action.name)
          )
        end)

      {:ok, dsl}
    end
  end

  defp arguments(action, exposed, argument) do
    if action.name in exposed and not Enum.any?(action.arguments, &(&1.name == :expected_version)),
      do: action.arguments ++ [argument],
      else: action.arguments
  end
end
