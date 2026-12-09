defmodule BreweryWeb.DashboardPage do
  @moduledoc """
  The brewery at a glance, the home page: the batches in production, the
  late batches, the ingredients low in stock and the shipments to approve
  (each opens its list, filtered); tiles side by side with the batches by
  stage (a slice opens the batches of its stage), the batches brewed by
  week, the latest quality tests and the ingredients low in stock; then
  the brew calendar, across the row.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, Ingredient, QualityTest, Shipment}
  alias BreweryWeb.{BatchesPage, BatchPage, IngredientsPage, QualityTestsPage, ShipmentsPage}

  component :dashboard_page do
    route "/"
    title("Dashboard")

    description "The brewery at a glance: what needs attention, the brew calendar, and the latest tests."

    authorize_with(Batch)

    template ~PYRO"""
    <div>
      <PageHeader title="Dashboard">
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
      </PageHeader>
      <DashboardGrid size={:tile} framed={false} label="What needs attention">
        <Metric label="In production" icon="flask"
          :pm-aggregate="active <- count of Batch.read where stage in [:brewing, :fermenting, :conditioning, :packaging]"
          :pm-to="BatchesPage with f.stage in [:brewing, :fermenting, :conditioning, :packaging]" />
        <Metric label="Late batches" icon="clock" action="Review"
          higher_is_better={false} warning_at={1.0} danger_at={3.0}
          :pm-aggregate="late <- count of Batch.late" :pm-to="BatchesPage with f.late? == true" />
        <Metric label="Low stock" icon="package" action="Reorder"
          higher_is_better={false} warning_at={1.0} danger_at={5.0}
          :pm-aggregate="low <- count of Ingredient.read where low_stock? == true"
          :pm-to="IngredientsPage with f.low_stock? == true" />
        <Metric label="To approve" icon="check-circle" action="Approve"
          higher_is_better={false} warning_at={1.0}
          :pm-aggregate="pending <- count of Shipment.read where status == :awaiting_approval"
          :pm-to="ShipmentsPage with f.status == :awaiting_approval" />
      </DashboardGrid>
      <DashboardGrid>
        <DashboardTile title="Batches by stage">
          <DonutChart label="Batches by stage" :pm-read="stages <- Batch.read" by={:stage}
            measure={count()} :pm-to="BatchesPage with f" />
        </DashboardTile>
        <DashboardTile title="Batches brewed by week">
          <LineChart label="Batches brewed by week" :pm-read="brewed <- Batch.read"
            by={week(:brew_date, 12)} measure={count()} />
        </DashboardTile>
        <DashboardTile title="Latest quality tests">
          <:actions><Link :pm-to="QualityTestsPage">View all</Link></:actions>
          <DataTable label="Latest quality tests" :pm-realtime="reload"
            :pm-read="tests <- QualityTest.read sort -tested_at limit 5">
            <:col :let={t} id="batch" label="Batch">
              <Link :pm-to="BatchPage(id: {t.batch.id})" :pm-open-in="modal">{t.batch.batch_number}</Link>
              <AvatarStack :pm-presence={t.batch} />
            </:col>
            <:col :let={t} id="kind" label="Test">{pm_text(t.kind)}</:col>
            <:col :let={t} id="passed" label="Result">
              <Badge variant={if t.passed, do: :success, else: :danger}>{if t.passed, do: "Passed", else: "Failed"}</Badge>
            </:col>
          </DataTable>
        </DashboardTile>
        <DashboardTile title="Low in stock">
          <:actions><Link :pm-to="IngredientsPage with f.low_stock? == true">View all</Link></:actions>
          <DataTable label="Ingredients low in stock"
            :pm-read="short <- Ingredient.read where low_stock? == true sort stock_kg limit 5">
            <:col :let={i} id="name" label="Ingredient">{i.name}</:col>
            <:col :pm-column={:stock_kg} label="Stock" />
            <:col :pm-column={:reorder_level_kg} label="Reorder" />
          </DataTable>
        </DashboardTile>
        <DashboardTile title="Brew calendar" span={:row}>
          <Calendar label="Brew calendar" :pm-visible-range={{:brew_date, :package_date}}
            :pm-read="brews <- Batch.read" :pm-realtime="reload">
            <:content :let={b}>
              <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>
              <AvatarStack :pm-presence={b} />
            </:content>
          </Calendar>
        </DashboardTile>
      </DashboardGrid>
    </div>
    """
  end
end
