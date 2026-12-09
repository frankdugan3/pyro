defmodule BreweryWeb.IngredientCategoriesPage do
  @moduledoc """
  The categories of the ingredients as a tree: a drag of a category (or its
  handle's keys: Space, the arrows, Space) moves it before or after another
  one, or inside it, and the move is saved at once.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.IngredientCategory

  component :ingredient_categories_page do
    route "/ingredient-categories"
    title("Ingredient categories")
    description "The categories of the ingredients, in a tree that the team orders."
    authorize_with(IngredientCategory)

    template ~PYRO"""
    <div>
      <PageHeader title="Ingredient categories">
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <Button :pm-run={create(IngredientCategory)} :pm-open-in="modal" variant={:solid} :shortcut="new_category: N">New category</Button>
        </:actions>
      </PageHeader>
      <TreeView label="Ingredient categories" grid :pm-reorder :pm-realtime="reload"
        :pm-read="categories <- IngredientCategory.read" />
    </div>
    """
  end
end
