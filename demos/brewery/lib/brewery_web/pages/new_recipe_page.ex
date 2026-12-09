defmodule BreweryWeb.NewRecipePage do
  @moduledoc """
  A new recipe on a page of its own: the form of the create, in the steps
  of `BreweryWeb.NewRecipeSteps`, with the page's own Save button, which
  shows on the last step only (before it, Enter is Next).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Recipe
  alias BreweryWeb.NewRecipeSteps

  component :new_recipe_page do
    route "/recipes/new"
    title("New recipe")
    description "A recipe, in steps."
    authorize_with(Recipe)

    template ~PYRO"""
    <div>
      <PageHeader title="New recipe" />
      <form :pm-form={create(Recipe)} :pm-draft="guard">
        <NewRecipeSteps />
        <Button type={:submit} variant={:solid}>Save the recipe</Button>
      </form>
    </div>
    """
  end
end
