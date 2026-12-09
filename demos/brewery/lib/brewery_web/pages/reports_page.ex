defmodule BreweryWeb.ReportsPage do
  @moduledoc """
  The charts of the brewery: the volume and the batches of the month with
  their weekly trend, the volume brewed by week, the batches by stage, the
  volume by recipe and stage, the lowest, average and highest pH by week, the
  failed tests by kind (every kind, a kind without failures at 0:
  `empty="show"`), the volume in each tank, the stock by kind of ingredient, and the shipments
  by month and customer and by carrier. A bar, a slice or a segment opens
  its list, filtered by its group.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, Ingredient, QualityTest, Shipment}
  alias BreweryWeb.{BatchesPage, IngredientsPage, QualityTestsPage, ShipmentsPage}

  component :reports_page do
    route "/reports"
    title("Reports")
    description "The production, the quality, the stock and the shipments in charts."
    authorize_with(Batch)

    template ~PYRO"""
    <div>
      <PageHeader title="Reports">
        <:meta><AvatarStack :presence={:page} /></:meta>
      </PageHeader>
      <DashboardGrid size={:tile} framed={false} label="This month">
        <Metric label="Volume brewed this month" icon="beer" trend_label="vs. last month"
          :aggregate="month_volume <- sum volume of Batch.this_month" :previous="Batch.last_month">
          <:chart>
            <Sparkline label="Volume brewed by week" :read="weekly_volume <- Batch.read"
              by={week(:brew_date, 8)} measure={sum(:volume)} />
          </:chart>
        </Metric>
        <Metric label="Batches brewed this month" icon="flask" trend_label="vs. last month"
          :aggregate="month_batches <- count of Batch.this_month" :previous="Batch.last_month">
          <:chart>
            <Sparkline label="Batches brewed by week" :read="weekly_batches <- Batch.read"
              by={week(:brew_date, 8)} measure={count()} />
          </:chart>
        </Metric>
        <Metric label="Failed tests" icon="thermometer" action="Review"
          higher_is_better={false} warning_at={1.0}
          :aggregate="failed <- count of QualityTest.read where passed == false"
          :to="QualityTestsPage with f.passed == false">
          <:chart>
            <Sparkline label="Failed tests by week" :read="weekly_failed <- QualityTest.read where passed == false"
              by={week(:tested_at, 8)} measure={count()} />
          </:chart>
        </Metric>
        <Metric label="Average pH, 7 days" icon="droplet" trend_label="vs. the 7 before"
          :aggregate="ph_week <- avg value of QualityTest.this_week where kind == :ph"
          :previous="QualityTest.last_week">
          <:chart>
            <Sparkline label="Average pH by week" :read="weekly_ph <- QualityTest.read where kind == :ph"
              by={week(:tested_at, 8)} measure={avg(:value)} />
          </:chart>
        </Metric>
      </DashboardGrid>
      <DashboardGrid>
        <DashboardTile title="Volume brewed by week">
          <LineChart label="Volume brewed by week" :read="volume_by_week <- Batch.read"
            by={week(:brew_date, 16)} measure={sum(:volume)} />
        </DashboardTile>
        <DashboardTile title="Batches by stage">
          <BarChart label="Batches by stage" :read="by_stage <- Batch.read" by={:stage}
            measure={count()} :to="BatchesPage with f" />
        </DashboardTile>
        <DashboardTile title="Volume by recipe and stage">
          <StackedBarChart label="Volume by recipe and stage" :read="by_recipe <- Batch.read"
            by={:recipe} series={:stage} measure={sum(:volume)} :to="BatchesPage with f" />
        </DashboardTile>
        <DashboardTile title="pH by week">
          <LineChart label="Lowest, average and highest pH by week"
            :read="ph <- QualityTest.read where kind == :ph" by={week(:tested_at, 16)}
            measure={[min(:value), avg(:value), max(:value)]} />
        </DashboardTile>
        <DashboardTile title="Failed tests by kind">
          <BarChart label="Failed tests by kind" empty="show"
            :read="failed_by_kind <- QualityTest.read where passed == false" by={:kind}
            measure={count()} />
        </DashboardTile>
        <DashboardTile title="Volume in the tanks">
          <BarChart label="Volume in the tanks"
            :read="in_tanks <- Batch.read where stage in [:brewing, :fermenting, :conditioning, :packaging]"
            by={:tank} measure={sum(:volume)} :to="BatchesPage with f" />
        </DashboardTile>
        <DashboardTile title="Stock by kind">
          <BarChart label="Stock by kind" unit="kg" :read="stock <- Ingredient.read" by={:kind}
            measure={sum(:stock_kg)} :to="IngredientsPage with f" />
        </DashboardTile>
        <DashboardTile title="Shipments by month">
          <AreaChart label="Shipments by month and customer" :read="shipped <- Shipment.read"
            by={month(:ship_date, 6)} series={:customer} measure={count()} />
        </DashboardTile>
        <DashboardTile title="Shipments by carrier">
          <DonutChart label="Shipments by carrier" :read="carriers <- Shipment.read" by={:carrier}
            measure={count()} :to="ShipmentsPage with f" />
        </DashboardTile>
      </DashboardGrid>
    </div>
    """
  end
end
