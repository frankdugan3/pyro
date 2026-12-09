defmodule BreweryWeb.BatchPage do
  @moduledoc """
  A batch: its stage and its recipe in the header, its actions, its form,
  and its tabs (kept in the URL): the latest quality tests, with a link to
  all of them (read ahead, `:pm-preload`, so the tab opens at once), the
  recipe, and its activity (its changes and its comments); a danger zone,
  shown only to a user who may dump the batch (`:pm-if-can`), whose Dump opens
  the action's form (its notes). From the batches it opens as a stacked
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
    <div :pm-get="batch <- Batch.read where id == {param(:id)}">
      <PageHeader title={batch.batch_number}>
        <:meta>
          <StageProgress batch={batch} />
          <Link :pm-to="RecipePage(id: {batch.recipe.id})" :pm-open-in="modal">{batch.recipe.name}</Link>
          <span :if={batch.volume != nil} data-part="volume">{pm_text(batch.volume)}</span>
          <span :if={batch.actual_abv != nil} data-part="abv">ABV {pm_text(batch.actual_abv)}</span>
          <AvatarStack :pm-presence={batch} />
        </:meta>
        <:actions>
          <Button :pm-run={advance(batch)} :pm-confirm="Move the batch to its next stage?" :shortcut="advance: A">Next stage</Button>
          <Button :pm-run={create(QualityTest, batch_id: batch.id)} :pm-open-in="modal" :pm-draft="guard" :shortcut="add_test: T">Add test</Button>
          <Button :pm-to="BatchComments(id: {batch.id})" :pm-open-in="drawer" :shortcut="comments: C">Comments</Button>
          <Button :pm-to="BatchesPage">All batches</Button>
        </:actions>
      </PageHeader>
      <Card title="The batch" :pm-form={update(batch)} :pm-draft="recover">
        <BatchFields />
      </Card>
      <Tabs label="The batch" :pm-bind="tab">
        <Tab value="quality">Quality</Tab>
        <Tab value="recipe">Recipe</Tab>
        <Tab value="activity">Activity</Tab>
        <:panel>
          <div :if={tab == "quality"} :pm-preload>
            <DataTable label="Quality tests" :pm-bind="tests" :pm-read="
              tests_read <- {batch}.quality_tests
                sort {tests.sort}, -tested_at
                limit 10
            ">
              <:col :pm-column={:kind} label="Test" />
              <:col :pm-column={:tested_at} label="Tested" :let={t}>{t.summary}</:col>
              <:col :pm-column={:value} :let={t}>
                <span :if={t.value != nil}>{format(t.value, :number)} {t.unit}</span>
              </:col>
              <:col :pm-column={:passed} label="Result" :let={t}>
                <Badge variant={if t.passed, do: :success, else: :danger}>{if t.passed, do: "Passed", else: "Failed"}</Badge>
              </:col>
            </DataTable>
            <Link :pm-to="QualityTestsPage with f.batch_id == {batch.id}">All {batch.test_count} tests</Link>
          </div>
          <div :if={tab == "recipe"}>
            <Link :pm-to="RecipePage(id: {batch.recipe.id})" :pm-open-in="modal">{batch.recipe.name}</Link>
          </div>
          <div :if={tab == "activity"}>
            <Timeline label="Activity" :pm-activity={batch} />
          </div>
        </:panel>
      </Tabs>
      <Section title="Danger zone" :pm-if-can={dump(batch)}>
        <p>A batch that failed is dumped: it cannot be packaged after this.</p>
        <Button :pm-run={dump(batch)} :pm-open-in="modal" :pm-draft="guard" variant={:outline}
          icon="droplet" :pm-confirm="Dump the batch? It cannot be packaged after this.">Dump the batch</Button>
      </Section>
    </div>
    """
  end
end
