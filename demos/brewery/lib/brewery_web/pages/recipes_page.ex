defmodule BreweryWeb.RecipesPage do
  @moduledoc """
  The recipes, by name unless the sort menu sorts them (`?s=-style`),
  found by their name: each links to its recipe; New recipe opens the
  recipe's form in steps. The selected recipes are retired together (the
  bulk `retire`; a recipe that is not active stays as it is).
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
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <Button :pm-run={create(Recipe)} :pm-open-in="modal" :pm-draft="recover"
            :pm-run-form={NewRecipeSteps} variant={:solid} :shortcut="new_recipe: N">New recipe</Button>
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f">
        <:search name="by_name" label="Recipe name" placeholder="IPA" :pm-where="contains(name, {input})" />
        <:sort><SortMenu :pm-bind="s" /></:sort>
      </FilterBar>
      <DataTable label="Recipes" :pm-bind="table" :pm-selectable
        :pm-read="recipes <- Recipe.read where {f} sort {s}, name page 25" :pm-realtime="update replace">
        <:col :pm-column={:name} :let={r} label="Recipe">
          <Link :pm-to="RecipePage(id: {r.id})">{r.name}</Link>
          <AvatarStack :pm-presence={r} />
        </:col>
        <:col :pm-column={:style} />
        <:col :pm-column={:status} />
      </DataTable>
      <Toolbar label="Selected recipes" :if={table.selection.count > 0}>
        <Button :pm-run={bulk(retire, table.selection)}
          :pm-confirm="Retire the selected recipes? Their batches stay.">Retire</Button>
      </Toolbar>
    </div>
    """
  end
end
