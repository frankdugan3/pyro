defmodule PyroManiac.Directives.Group do
  @moduledoc """
  `:pm-group` groups the items of a component by a field.

      :pm-group={:field}

  The value is an enum or a boolean attribute, or a `belongs_to`, of the
  read's resource.

    * On a DataTable with `:pm-read`, the rows are grouped, with a count
      and the columns' summaries for each group
      (`PyroManiac.Template.Ash.Grouped`).
    * On a Gantt with `:pm-visible-range`, the bars are grouped into rows
      (`PyroManiac.Template.Ash.Boards`).

  **Where:** a DataTable or a Gantt with `:pm-read`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <DataTable label="Batches by stage" :pm-group={:stage}
        :pm-read="by_stage <- Batch.read where {f} sort -batch_number page 100" :pm-realtime="reload">

  **Errors:** a field that is not an enum, a boolean or a `belongs_to`; a
  component that groups neither rows nor items.

  **Runtime:** `grouped.tsx` (a table's groups), `views.ts` (a Gantt's).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :group,
    on: [:component],
    group: :lists,
    runtime: ["grouped.tsx", "views.ts"],
    doc:
      "Groups the items of a `:pm-visible-range` (`<Gantt :pm-visible-range={...} :pm-group={:stage}>`), or a DataTable's rows (`<DataTable :pm-read=\"...\" :pm-group={:stage}>`), by an enum or a boolean attribute or a `belongs_to`."

  alias PyroManiac.Template.Ash.{Boards, Grouped, SolidBoards}

  @impl true
  def check(d, node, env) do
    if Grouped.table_group?(node, env),
      do: Grouped.check_group(d, node, env),
      else: Boards.check_group(d, node, env)
  end

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
