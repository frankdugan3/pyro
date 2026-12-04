defmodule Brewery.Checks.ActorRole do
  @moduledoc """
  The actor has one of the roles (`roles: [...]`), or any role without the
  option. A simple check: the strict check of `Ash.can?/3` decides it with no
  query, so the interface shows exactly what the actor can do.
  """
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(opts) do
    case opts[:roles] do
      nil -> "the actor has a role"
      roles -> "the actor has a role in #{inspect(roles)}"
    end
  end

  @impl true
  def requires_original_data?(_, _), do: false

  @impl true
  def match?(%{role: role}, _context, opts) when not is_nil(role) do
    case opts[:roles] do
      nil -> true
      roles -> role in roles
    end
  end

  def match?(_actor, _context, _opts), do: false
end
