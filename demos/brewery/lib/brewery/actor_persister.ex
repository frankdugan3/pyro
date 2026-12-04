defmodule Brewery.ActorPersister do
  @moduledoc false
  # The actor of an AshOban job (an export runs as the user who asked): the
  # user's id in the job, the user again when it runs. Looking up the actor
  # is not an action of the actor, so it does not authorize.
  use AshOban.ActorPersister

  @impl true
  def store(%Brewery.Accounts.User{id: id}), do: %{"type" => "user", "id" => id}

  @impl true
  def lookup(%{"type" => "user", "id" => id}),
    do: Ash.get(Brewery.Accounts.User, id, authorize?: false)

  def lookup(nil), do: {:ok, nil}
end
