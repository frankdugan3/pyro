defmodule BreweryWeb.RecipePage do
  @moduledoc """
  A recipe, its state (activate, retire, revise), and its tabs (kept in the
  URL): its latest batches (a batch's row opens on its latest tests, read
  when it opens; the open rows are in the URL, `batch_table[open]=...`),
  with a link to all of them, its ingredients in the order
  of the brew day (a row's handle moves it, by the pointer or the keys:
  the recipe's `PyroManiac.Ordering`), its tasting notes (or an empty
  state without them), and its activity (who attached which photo).
  Retire asks first only when the recipe has batches.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Recipe
  alias BreweryWeb.{BatchesPage, BatchPage, StageProgress}

  component :recipe_page do
    route "/recipes/:id"
    title("Recipe")
    description "A recipe and its batches."
    authorize_with(Recipe)

    template ~PYRO"""
    <div :get="recipe <- Recipe.read where id == {param(:id)}" :realtime="update replace, destroy remove">
      <PageHeader title={recipe.name}>
        <:description>{recipe.description}</:description>
        <:meta>
          <AvatarStack :presence={recipe} />
        </:meta>
        <:actions>
          <Button :run={activate(recipe)}>Activate</Button>
          <Button :run={retire(recipe)}
            :confirm={if recipe.batch_count > 0, do: "The recipe has batches. Retire it? The batches stay."}>Retire</Button>
          <Button :run={revise(recipe)} :shortcut="revise: R">Revise</Button>
        </:actions>
      </PageHeader>
      <Steps label="Status" :workflow={recipe} />
      <Tabs label="The recipe" :url="tab">
        <Tab value="batches">Batches</Tab>
        <Tab value="ingredients">Ingredients</Tab>
        <Tab value="tasting">Tasting</Tab>
        <Tab value="activity">Activity</Tab>
        <:panel>
          <div :if={tab == "ingredients"}>
            <DataTable label="Ingredients of the recipe" :realtime="reload"
              :read="ingredients <- {recipe}.recipe_ingredients sort position"
              :on-move={run(move(detail(:id)), target_id: detail(:target), placement: detail(:position))}>
              <:col id="ingredient" label="Ingredient" :let={i}>{i.ingredient.name}</:col>
              <:col :field={:quantity} :let={i}>{text(i.quantity)} {text(i.unit)}</:col>
              <:col :field={:addition} />
              <:col :field={:minute} label="Minute" />
            </DataTable>
          </div>
          <div :if={tab == "batches"}>
            <DataTable label="Batches of the recipe" :as="batch_table"
              :read="batches <- {recipe}.batches sort -brew_date limit 5">
              <:col :field={:batch_number} label="Batch" :let={b}>
                <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
              </:col>
              <:col :field={:stage} :let={b}>
                <StageProgress batch={b} />
              </:col>
              <:col :field={:brew_date} label="Brew day" />
              <:col :field={:volume} />
              <:expansion :let={b}>
                <ul data-part="latest-tests" :read="tests <- {b}.quality_tests sort -tested_at limit 3">
                  <li :for={t <- tests}>{t.summary}</li>
                </ul>
              </:expansion>
            </DataTable>
            <Link :to="BatchesPage with f.recipe_id == {recipe.id}">All {recipe.batch_count} batches</Link>
          </div>
          <div :if={tab == "tasting"}>
            <p :if={recipe.tasting_notes != nil}>{recipe.tasting_notes}</p>
            <EmptyState :if={recipe.tasting_notes == nil} title="No tasting notes yet" />
          </div>
          <div :if={tab == "activity"}>
            <Timeline label="Activity" :activity={recipe} />
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
