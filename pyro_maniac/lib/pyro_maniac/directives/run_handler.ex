defmodule PyroManiac.Directives.RunHandler do
  @moduledoc """
  `pm_run(...)` in an `:on-*` runs an action on the record of the event's
  detail.

      :on-event={pm_run(action(detail(:id)), input: detail(:key), ...)}

  The value is a call of an action of the resource of the component's
  `:pm-read`, on the record whose id the detail carries, and its inputs
  from the detail (`detail(:key)`). The move is predicted in the read.

  **Where:** an `:on-*` of a component with `:pm-read` (a Calendar, a
  Gantt, a TreeView, a KanbanBoard).

  **Example** (Brewery, `pages/batches_page.ex`):

      <Calendar label="Brew days" :pm-visible-range={{:brew_date, :package_date}}
        :on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}>

  **Errors:** no `:pm-read` on the component; an action that the resource
  does not expose; a detail key that the event does not have, or of the
  wrong type.

  **Runtime:** `action.tsx`, `views.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :run,
    on: [:component],
    group: :boards,
    listed: false,
    runtime: ["action.tsx", "views.ts"],
    doc:
      "Runs an action on the record of the event's detail: `:on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start))}`."

  alias PyroManiac.Template.Ash.{Boards, SolidBoards}

  @impl true
  def check(d, node, env), do: Boards.check_handler(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
