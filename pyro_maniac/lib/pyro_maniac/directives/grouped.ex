defmodule PyroManiac.Directives.Grouped do
  @moduledoc """
  `:pm-grouped` is internal: the check of a `:pm-read` on a chart, or of a
  `:pm-group` on a DataTable, adds it with the grouped measure that the
  lowering reads in one call (`PyroManiac.Template.Ash.Grouped`).

  An app does not write it.

  **Where:** a chart or a DataTable with `:pm-read`.

  **Example** (Brewery, `pages/reports_page.ex`): a chart whose read the
  check makes a grouped measure.

      <Sparkline label="Volume brewed by week" :pm-read="weekly_volume <- Batch.read"
        by={week(:brew_date, 8)} measure={sum(:volume)} />

  **Errors:** none of its own.

  **Runtime:** `grouped.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :grouped,
    on: [:component],
    group: :dashboards,
    internal: true,
    listed: false,
    runtime: ["grouped.tsx"],
    doc: "The grouped measure of a chart or a grouped DataTable (added by the read)."

  alias PyroManiac.Template.Ash.SolidGrouped

  @impl true
  def solid(d, node, ctx), do: SolidGrouped.lower(d, node, ctx)
end
