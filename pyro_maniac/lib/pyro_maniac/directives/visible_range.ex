defmodule PyroManiac.Directives.VisibleRange do
  @moduledoc """
  `:pm-visible-range` limits the `:pm-read` to the days that the component
  shows, by the records' date fields, and fills its time axis.

      :pm-visible-range={{:start_field, :end_field}}
      :pm-visible-range={:field}

  The value is a date or datetime attribute, or a start and an end. The
  read follows the component's `range` (`PyroManiac.Template.Ash.Boards`):
  a page of the Calendar, the window of the Gantt.

  **Where:** a component with a `range` (a Calendar, a Gantt, a horizontal
  Timeline) and `:pm-read`.

  **Companions:** `:pm-group` (a Gantt's rows).

  **Example** (Brewery, `pages/batches_page.ex`):

      <Calendar label="Brew days" :pm-visible-range={{:brew_date, :package_date}}
        :pm-read="brews <- Batch.read where {f}" :pm-realtime="reload">

  **Errors:** a field that is not a date; a component without a `range`;
  no `:pm-read`.

  **Runtime:** `views.ts`, `read.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"visible-range",
    on: [:component],
    group: :boards,
    companions: [:group],
    runtime: ["views.ts", "read.ts"],
    doc:
      "Limits the `:pm-read` to the days that the component shows, by the records' date fields: `:pm-visible-range={{:brew_date, :package_date}}` or `:pm-visible-range={:due_on}`."

  alias PyroManiac.Template.Ash.{Boards, SolidBoards}

  @impl true
  def check(d, node, env), do: Boards.check_range(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
