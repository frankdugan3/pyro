defmodule BreweryWeb.BatchPage do
  @moduledoc """
  A batch: its stage and its recipe in the header, its actions, its form,
  and its tabs (kept in the URL): the latest quality tests, with a link to
  all of them, the recipe, and its activity (its changes and its comments). From the batches it opens as a stacked
  modal, with Previous and Next in the list; from a direct link it is a
  page.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, QualityTest}

  alias BreweryWeb.{
    BatchComments,
    BatchesPage,
    BatchFields,
    QualityTestsPage,
    RecipePage,
    StageProgress
  }

  component :batch_page do
    route "/batches/:id"
    title("Batch")
    description "A batch, its recipe and its quality tests."
    authorize_with(Batch)

    template ~PYRO"""
    <div :get="batch <- Batch.read where id == {param(:id)}">
      <PageHeader title={batch.batch_number}>
        <:meta>
          <StageProgress batch={batch} />
          <Link :to="RecipePage(id: {batch.recipe.id})" :open="modal">{batch.recipe.name}</Link>
          <span :if={batch.volume != nil} data-part="volume">{text(batch.volume)}</span>
          <span :if={batch.actual_abv != nil} data-part="abv">ABV {text(batch.actual_abv)}</span>
          <AvatarStack :presence={batch} />
        </:meta>
        <:actions>
          <Button :run={advance(batch)} :confirm="Move the batch to its next stage?" :shortcut="advance: A">Next stage</Button>
          <Button :run={create(QualityTest, batch_id: batch.id)} :open="modal" :draft={:guard} :shortcut="add_test: T">Add test</Button>
          <Button :to="BatchComments(id: {batch.id})" :open="drawer" :shortcut="comments: C">Comments</Button>
          <Button :to="BatchesPage">All batches</Button>
        </:actions>
      </PageHeader>
      <form :form="update(batch)" :draft={:recover}>
        <BatchFields />
        <Button type={:submit} variant={:solid}>Save</Button>
      </form>
      <Tabs label="The batch" :url="tab">
        <Tab value="quality">Quality</Tab>
        <Tab value="recipe">Recipe</Tab>
        <Tab value="activity">Activity</Tab>
        <:panel>
          <div :if={tab == "quality"}>
            <DataTable label="Quality tests" :as="tests" :read="
              t <- {batch}.quality_tests
                sort {tests.sort}, -tested_at
                limit 10
            ">
              <:col :field={:kind} label="Test" />
              <:col :field={:tested_at} label="Tested" :let={t}>{t.summary}</:col>
              <:col :field={:value} :let={t}>
                <span :if={t.value != nil}>{format(t.value, :number)} {t.unit}</span>
              </:col>
              <:col :field={:passed} label="Result" :let={t}>
                <Badge variant={if t.passed, do: :success, else: :danger}>{if t.passed, do: "Passed", else: "Failed"}</Badge>
              </:col>
            </DataTable>
            <Link :to="QualityTestsPage with f.batch_id == {batch.id}">All {batch.test_count} tests</Link>
          </div>
          <div :if={tab == "recipe"}>
            <Link :to="RecipePage(id: {batch.recipe.id})" :open="modal">{batch.recipe.name}</Link>
          </div>
          <div :if={tab == "activity"}>
            <Timeline label="Activity" :activity={batch} />
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
