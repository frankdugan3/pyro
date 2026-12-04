defmodule BreweryWeb.RecipesPage do
  @moduledoc """
  The recipes, by name unless the sort menu sorts them (`?s=-style`),
  found by their name: each links to its recipe; New recipe opens the
  recipe's form in steps.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Recipe
  alias BreweryWeb.{NewRecipeSteps, RecipePage}

  component :recipes_page do
    route "/recipes"
    title("Recipes")
    description "The beers of the brewery, by name."
    authorize_with(Recipe)

    template ~PYRO"""
    <div>
      <PageHeader title="Recipes">
        <:meta><AvatarStack :presence={:page} /></:meta>
        <:actions>
          <Button :run={create(Recipe)} :open="modal" :draft={:recover}
            :form-fragment={NewRecipeSteps} variant={:solid} :shortcut="new_recipe: N">New recipe</Button>
        </:actions>
      </PageHeader>
      <FilterBar :as="f">
        <:search name="by_name" label="Recipe name" placeholder="IPA" :where="contains(name, {input})" />
        <:sort><SortMenu :as="s" /></:sort>
      </FilterBar>
      <DataTable label="Recipes" :read="recipes <- Recipe.read where {f} sort {s}, name page 25">
        <:col :field={:name} :let={r} label="Recipe">
          <Link :to="RecipePage(id: {r.id})">{r.name}</Link>
          <AvatarStack :presence={r} />
        </:col>
        <:col :field={:style} />
        <:col :field={:status} />
      </DataTable>
    </div>
    """
  end
end
