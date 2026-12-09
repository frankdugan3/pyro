defmodule BreweryWeb.QualityTestsPage do
  @moduledoc """
  The quality tests, the latest first, 25 to a page: filtered by the
  filter bar (a batch's "All tests" link sets `f.batch_id`), sorted by the
  headers. Each links to its batch, which opens as a modal. The user's
  saved filters stay in the browser (`:presets="client"`).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.QualityTest
  alias BreweryWeb.BatchPage

  component :quality_tests_page do
    route "/quality-tests"
    title("Quality tests")
    description "Every measure and tasting of the batches, the latest first."
    authorize_with(QualityTest)

    template ~PYRO"""
    <div>
      <PageHeader title="Quality tests">
        <:meta><AvatarStack :presence={:page} /></:meta>
      </PageHeader>
      <FilterBar :as="f" :presets="client" :facets>
        <:search name="failed" label="Failed" :where="passed == false" />
        <:presets><PresetMenu /></:presets>
      </FilterBar>
      <DataTable label="Quality tests" :as="table" :read="
        tests <- QualityTest.read
          where {f}
          sort {table.sort}, -tested_at
          page {pager}
      " :realtime="create prepend, update replace, destroy remove">
        <:col :field={:batch} :let={t}>
          <Link :to="BatchPage(id: {t.batch.id})" :open="modal">{t.batch.batch_number}</Link>
          <AvatarStack :presence={t.batch} />
        </:col>
        <:col :field={:kind} label="Test" />
        <:col :field={:tested_at} label="Tested" :let={t}>{t.summary}</:col>
        <:col :field={:value} :let={t}>
          <span :if={t.value != nil}>{format(t.value, :number)} {t.unit}</span>
        </:col>
        <:col :field={:passed} label="Result" :let={t}>
          <Badge variant={if t.passed, do: :success, else: :danger}>{if t.passed, do: "Passed", else: "Failed"}</Badge>
        </:col>
      </DataTable>
      <Pagination :as="pager" page_size={25} />
    </div>
    """
  end
end
