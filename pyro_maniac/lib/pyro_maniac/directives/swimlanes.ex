defmodule PyroManiac.Directives.Swimlanes do
  @moduledoc """
  `:pm-swimlanes` splits the lanes of a `:pm-lanes` board into rows by
  another field; a card moved into another row takes its value.

      :pm-swimlanes={:field}

  The value is a field of the board's `rows` (`PyroManiac.KanBan`): an
  enum attribute or a `belongs_to`.

  **Where:** beside `:pm-lanes`.

  **Example** (Brewery, `pages/cellar_page.ex`):

      <KanbanBoard label="Cellar tasks by assignee" :pm-lanes={:stage} :pm-swimlanes={:assignee}>

  **Errors:** no `:pm-lanes` beside it; a field that is not in the board's
  `rows`.

  **Runtime:** `board.ts`, `views.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :swimlanes,
    on: [:component],
    group: :boards,
    host: [:lanes],
    runtime: ["board.ts", "views.ts"],
    doc:
      "Splits the lanes of a `:pm-lanes` board into rows by another field (swimlanes), which a move changes too: `<KanbanBoard :pm-read=\"t <- Task.read\" :pm-lanes={:stage} :pm-swimlanes={:assignee}>`."

  alias PyroManiac.Template.Ash.{Boards, SolidBoards}

  @impl true
  def check(d, node, env), do: Boards.check_rows(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
