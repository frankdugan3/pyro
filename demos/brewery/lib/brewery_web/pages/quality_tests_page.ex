defmodule BreweryWeb.QualityTestsPage do
  @moduledoc """
  The quality tests, the latest first, 25 to a page: filtered by the
  filter bar (a batch's "All tests" link sets `f.batch_id`), sorted by the
  headers. Each links to its batch, which opens as a modal. The user's
  saved filters stay in the browser (`:pm-saved-filters="client"`).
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
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-saved-filters="client" :pm-search-counts>
        <:search name="failed" label="Failed" :pm-where="passed == false" />
        <:presets><PresetMenu /></:presets>
      </FilterBar>
      <DataTable label="Quality tests" :pm-bind="table" :pm-read="
        tests <- QualityTest.read
          where {f}
          sort {table.sort}, -tested_at
          page {pager}
      " :pm-realtime="create prepend, update replace, destroy remove">
        <:col :pm-column={:batch} :let={t}>
          <Link :pm-to="BatchPage(id: {t.batch.id})" :pm-open-in="modal">{t.batch.batch_number}</Link>
          <AvatarStack :pm-presence={t.batch} />
        </:col>
        <:col :pm-column={:kind} label="Test" />
        <:col :pm-column={:tested_at} label="Tested" :let={t}>{t.summary}</:col>
        <:col :pm-column={:value} :let={t}>
          <span :if={t.value != nil}>{format(t.value, :number)} {t.unit}</span>
        </:col>
        <:col :pm-column={:passed} label="Result" :let={t}>
          <Badge variant={if t.passed, do: :success, else: :danger}>{if t.passed, do: "Passed", else: "Failed"}</Badge>
        </:col>
      </DataTable>
      <Pagination :pm-bind="pager" page_size={25} />
    </div>
    """
  end
end
