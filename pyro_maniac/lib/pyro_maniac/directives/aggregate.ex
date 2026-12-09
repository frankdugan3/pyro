defmodule PyroManiac.Directives.Aggregate do
  @moduledoc """
  `:pm-aggregate` measures a read's records: a count, or a sum, an
  average, a minimum or a maximum of a field. The number is bound in the
  whole template and fills a component's `measure` (a Metric's value).

      :pm-aggregate="name <- count of Resource.action where ..."
      :pm-aggregate="name <- sum field of Resource.action"

  The value is a measure, `of`, and a read as `:pm-read`'s without `sort`
  and `page` (`PyroManiac.Template.Ash.Grouped`). It runs on the server
  with the actor's scope.

  **Where:** an element or a component.

  **Companions:** `:pm-compare-to`.

  **Example** (Brewery, `pages/reports_page.ex`):

      <Metric label="Volume brewed this month" icon="beer" trend_label="vs. last month"
        :pm-aggregate="month_volume <- sum volume of Batch.this_month" :pm-compare-to={Batch.last_month}>

  **Errors:** a measure of a field that is not a number; a read that the
  resource does not expose; a resource that cannot aggregate.

  **Runtime:** `grouped.tsx` (`createAggregate`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :aggregate,
    syntax: PyroManiac.Template.Ash.AggregateSyntax,
    on: [:element, :component],
    group: :dashboards,
    companions: [:"compare-to"],
    runtime: ["grouped.tsx"],
    doc:
      "A measure of a read's records, bound as a number in the whole template and filling a component's `measure` (a Metric's value): `:pm-aggregate=\"n <- count of Batch.late\"` (`{n}`, `:if={n > 0}`), `:pm-aggregate=\"v <- sum volume_l of Batch.this_month\"`."

  alias PyroManiac.Template.Ash.{Grouped, SolidGrouped}

  @impl true
  def check(d, node, env), do: Grouped.check_aggregate(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidGrouped.lower(d, node, ctx)

  @impl true
  def bound(:solid, d), do: SolidGrouped.bound(d)
  def bound(_target, _d), do: %{}
end
