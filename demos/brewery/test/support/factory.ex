defmodule Brewery.Factory do
  @moduledoc "The records of the tests, through the actions (an admin as the actor)."

  alias Brewery.Production.{Batch, Recipe, Staff}

  @password "brewery-test"

  def password, do: @password

  @doc "A user with a role and a password."
  def user(role, attrs \\ %{}) do
    Ash.Seed.seed!(
      Brewery.Accounts.User,
      Map.merge(
        %{
          email: "#{role}-#{System.unique_integer([:positive])}@brewery.test",
          name: "#{role |> to_string() |> String.capitalize()} Tester",
          role: role,
          hashed_password: Bcrypt.hash_pwd_salt(@password)
        },
        attrs
      )
    )
  end

  @doc """
  The user signed in: a token for the user (stored, as the sign-in stores
  it), in the metadata of the user, for a session. Any user: of the factory
  or of the seed.
  """
  def signed_in(user) do
    {:ok, token, _claims} = AshAuthentication.Jwt.token_for_user(user)
    Ash.Resource.put_metadata(user, :token, token)
  end

  def recipe(actor, attrs \\ %{}) do
    Ash.create!(
      Recipe,
      Map.merge(%{name: "Recipe #{System.unique_integer([:positive])}", style: :ipa}, attrs),
      actor: actor
    )
  end

  def staff(actor, attrs \\ %{}) do
    Ash.create!(
      Staff,
      Map.merge(%{name: "Staff #{System.unique_integer([:positive])}", role: :brewer}, attrs),
      actor: actor
    )
  end

  def batch(actor, attrs \\ %{}) do
    recipe = Map.get_lazy(attrs, :recipe, fn -> recipe(actor) end)

    Ash.create!(
      Batch,
      attrs
      |> Map.delete(:recipe)
      |> Enum.into(%{
        batch_number: "B-#{System.unique_integer([:positive])}",
        recipe_id: recipe.id
      }),
      actor: actor
    )
  end
end
