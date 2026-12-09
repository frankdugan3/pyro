defmodule PyroManiac.Resource.Verifiers.VerifyInputs do
  @moduledoc false

  # Each `input` names a public attribute or a public argument of an action
  # of the resource, once.

  use Spark.Dsl.Verifier

  alias PyroManiac.Resource.Input
  alias Spark.Dsl.Verifier

  @impl true
  def verify(dsl) do
    module = Verifier.get_persisted(dsl, :module)
    inputs = for %Input{} = i <- Verifier.get_entities(dsl, [:pyro_maniac]), do: i

    fields =
      for(%{public?: true, name: n} <- Ash.Resource.Info.attributes(dsl), do: n) ++
        for %{arguments: args} <- Ash.Resource.Info.actions(dsl),
            %{public?: true, name: n} <- args,
            do: n

    Enum.reduce_while(inputs, {:ok, MapSet.new()}, fn input, {:ok, seen} ->
      cond do
        input.field in seen ->
          {:halt,
           error(module, input, "`input #{inspect(input.field)}` is given twice: keep one")}

        input.field not in fields ->
          {:halt,
           error(
             module,
             input,
             "`input #{inspect(input.field)}` names no public attribute or argument of #{inspect(module)}"
           )}

        true ->
          {:cont, {:ok, MapSet.put(seen, input.field)}}
      end
    end)
    |> case do
      {:ok, _} -> :ok
      error -> error
    end
  end

  defp error(module, input, message) do
    {:error,
     Spark.Error.DslError.exception(
       module: module,
       path: [:pyro_maniac, :input, input.field],
       location: Spark.Dsl.Entity.anno(input),
       message: message
     )}
  end
end
