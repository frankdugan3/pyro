defmodule BreweryWeb.TodayPage do
  @moduledoc """
  What needs the brewery today, at a glance: the numbers of the day (the
  late batches, the batches in production, the volume in the tanks and
  brewed this month, the tanks ready (a generic action, `:call`), the
  tests failed in the last seven days), then tiles side by side: the
  batches by brewer and stage across the page and the volume by stage
  (whose cells and bars open the batches they count), the late batches, the batches in production and
  the latest quality tests (each with a link to its whole list), the
  batches brewed by week and the volume in the tanks.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, QualityTest, Tank}
  alias BreweryWeb.{BatchesPage, BatchPage, QualityTestsPage}

  component :today_page do
    route "/today"
    title("Today")

    description "The numbers of the day, the late batches, the batches in production, and the latest quality tests."

    authorize_with(Batch)

    template ~PYRO"""
    <div>
      <PageHeader title="Today">
        <:meta><AvatarStack :presence={:page} /></:meta>
      </PageHeader>
      <DashboardGrid size={:tile} framed={false} label="The numbers of the day">
        <Metric label="Late batches" icon="clock" action="Review"
          higher_is_better={false} warning_at={1.0} danger_at={3.0}
          :aggregate="late_count <- count of Batch.late" :to="BatchesPage with f.late? == true" />
        <Metric label="In production" icon="flask"
          :aggregate="active_count <- count of Batch.read where stage in [:brewing, :fermenting, :conditioning, :packaging]"
          :to="BatchesPage with f.stage in [:brewing, :fermenting, :conditioning, :packaging]" />
        <Metric label="Volume in the tanks" icon="tank"
          :aggregate="tank_volume <- sum volume of Batch.read where stage in [:brewing, :fermenting, :conditioning, :packaging]" />
        <Metric label="Volume brewed this month" icon="beer" trend_label="vs. last month"
          :aggregate="month_volume <- sum volume of Batch.this_month" :previous="Batch.last_month" />
        <Metric label="Tanks ready" icon="check-circle" :call="ready <- Tank.count_ready" value={ready} />
        <Metric label="Tests failed, 7 days" icon="thermometer" action="Review"
          trend_label="vs. the 7 before"
          higher_is_better={false} warning_at={1.0} danger_at={3.0}
          :aggregate="failed_week <- count of QualityTest.this_week where passed == false"
          :previous="QualityTest.last_week"
          :to="QualityTestsPage with f.passed == false" />
      </DashboardGrid>
      <DashboardGrid>
        <DashboardTile title="Batches by brewer and stage" span={:row}>
          <PivotTable label="Batches by brewer and stage" row_label="Brewer"
            :read="by_brewer <- Batch.read" rows={:brewer} columns={:stage} measure={count()}
            :to="BatchesPage with f" />
        </DashboardTile>
        <DashboardTile title="Volume by stage">
          <BarChart label="Volume by stage"
            :read="by_stage <- Batch.read" by={:stage} measure={sum(:volume)}
            :to="BatchesPage with f" />
        </DashboardTile>
        <DashboardTile title="Late">
          <:actions><Link :to="BatchesPage with f.late? == true">View all</Link></:actions>
          <p :if={late_count == 0} data-part="none">No late batches.</p>
          <DataTable :if={late_count != 0} label="Late batches" :realtime="update replace"
            :read="late <- Batch.late sort package_date limit 5">
            <:col :let={b} id="batch_number" label="Batch">
              <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
            </:col>
            <:col :let={b} id="stage" label="Stage">
              <Badge variant={b.stage_tone}>{text(b.stage)}</Badge>
            </:col>
            <:col :let={b} id="package_date" label="Due">{b.package_date}</:col>
          </DataTable>
        </DashboardTile>
        <DashboardTile title="In production">
          <:actions>
            <Link :to="BatchesPage with f.stage in [:brewing, :fermenting, :conditioning, :packaging]">View all</Link>
          </:actions>
          <DataTable
            label="Batches in production"
            :realtime="reload"
            :read="active <- Batch.read where stage in [:brewing, :fermenting, :conditioning, :packaging] sort brew_date limit 5"
          >
            <:col :let={b} id="batch_number" label="Batch">
              <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
              <AvatarStack :presence={b} />
            </:col>
            <:col :let={b} id="stage" label="Stage">
              <Badge variant={b.stage_tone}>{text(b.stage)}</Badge>
            </:col>
          </DataTable>
        </DashboardTile>
        <DashboardTile title="Latest quality tests">
          <:actions><Link :to="QualityTestsPage">View all</Link></:actions>
          <DataTable label="Latest quality tests" :realtime="reload"
            :read="tests <- QualityTest.read sort -tested_at limit 5">
            <:col :let={t} id="batch" label="Batch">
              <Link :to="BatchPage(id: {t.batch.id})" :open="modal">{t.batch.batch_number}</Link>
              <AvatarStack :presence={t.batch} />
            </:col>
            <:col :let={t} id="kind" label="Test">{text(t.kind)}</:col>
            <:col :let={t} id="passed" label="Result">
              <Badge variant={if t.passed, do: :success, else: :danger}>{if t.passed, do: "Passed", else: "Failed"}</Badge>
            </:col>
          </DataTable>
        </DashboardTile>
        <DashboardTile title="Batches brewed by week">
          <LineChart label="Batches brewed by week" :read="brewed <- Batch.read"
            by={week(:brew_date, 12)} measure={count()} />
        </DashboardTile>
        <DashboardTile title="Volume in the tanks">
          <BarChart label="Volume in the tanks"
            :read="in_tanks <- Batch.read where stage in [:brewing, :fermenting, :conditioning, :packaging]"
            by={:tank} measure={sum(:volume)} :to="BatchesPage with f" />
        </DashboardTile>
      </DashboardGrid>
    </div>
    """
  end
end
