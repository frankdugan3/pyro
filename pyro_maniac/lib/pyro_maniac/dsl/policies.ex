defmodule PyroManiac.Dsl.Policies do
  @moduledoc false

  # Policies that a resource extension adds to its resource (comments,
  # notifications, preferences), built as `policy ... do authorize_if ...
  # end` would build them. They are added after the resource's own, so an
  # app's `forbid_if` still applies.

  alias Spark.Dsl.Transformer

  @doc "Adds `policy condition do authorize_if check ... end` for each `{condition, checks}`."
  def add(dsl, policies) do
    if Ash.Policy.Authorizer in Transformer.get_persisted(dsl, :authorizers, []),
      do: Enum.reduce_while(policies, {:ok, dsl}, &add_one/2),
      else: {:ok, dsl}
  end

  defp add_one({condition, checks, description}, {:ok, dsl}) do
    case build(condition, checks, description) do
      {:ok, policy} ->
        {:cont, {:ok, Transformer.add_entity(dsl, [:policies], policy, type: :append)}}

      {:error, error} ->
        {:halt, {:error, error}}
    end
  end

  defp build(condition, checks, description) do
    with {:ok, checks} <- checks(checks) do
      Transformer.build_entity(Ash.Policy.Authorizer, [:policies], :policy,
        condition: condition,
        policies: checks,
        description: description
      )
    end
  end

  defp checks(checks) do
    Enum.reduce_while(checks, {:ok, []}, fn check, {:ok, acc} ->
      case Transformer.build_entity(Ash.Policy.Authorizer, [:policies, :policy], :authorize_if,
             check: check
           ) do
        {:ok, built} -> {:cont, {:ok, acc ++ [built]}}
        error -> {:halt, error}
      end
    end)
  end

  @doc "Whether a transformer of the policy authorizer: the policies are added before it runs."
  def authorizer_transformer?(module) do
    String.starts_with?(inspect(module), ["Ash.Policy.Authorizer", "Ash.Policy."])
  end
end
