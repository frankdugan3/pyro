defmodule PyroManiac.Directives.Lanes do
  @moduledoc """
  `:pm-lanes` groups the records of a board's `:pm-read` into the lanes of
  the resource's board (`PyroManiac.KanBan`), and moves a card with the
  board's move action.

      :pm-lanes={:field}

  The value is the field of the board's lanes: an enum attribute (static
  lanes) or a `belongs_to` (dynamic lanes, which the user adds, renames
  and orders). A move is predicted, and blocked while another user moves
  the same card.

  **Where:** a component with `lanes` (a KanbanBoard) and `:pm-read`.

  **Companions:** `:pm-swimlanes`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <KanbanBoard label="Batches by stage" :pm-lanes={:stage} moving_label="Moving"
        :pm-read="board <- Batch.read where {f}"
        :pm-realtime="create append, update replace, destroy remove">

  **Errors:** a resource without `PyroManiac.KanBan`; a field that is not
  its lane field; a component without `lanes`; no `:pm-read`.

  **Runtime:** `board.ts`, `views.ts`, `live.ts` (the move lock).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :lanes,
    on: [:component],
    group: :boards,
    companions: [:swimlanes],
    runtime: ["board.ts", "views.ts", "live.ts"],
    doc:
      "Groups the records of the `:pm-read` into the lanes of the resource's board, and moves them: `<KanbanBoard :pm-read=\"b <- Batch.read\" :pm-lanes={:stage}>`."

  alias PyroManiac.Template.Ash.{Boards, SolidBoards}

  @impl true
  def check(d, node, env), do: Boards.check_lanes(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
