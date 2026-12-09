defmodule PyroManiac.Directives.Selectable do
  @moduledoc """
  `:pm-selectable` makes the rows of a DataTable selectable: the
  selection is `table.selection` (the `:pm-bind` name), which
  `pm_run`'s bulk actions take (`:pm-run={bulk(advance, table.selection)}`).

      :pm-selectable

  A flag.

  **Where:** a DataTable with `:pm-bind` and `:pm-read`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <DataTable label="Batches" :pm-bind="table" :pm-selectable :pm-read="
        batches <- Batch.read
          where {f}
          sort {table.sort}, -batch_number

  **Errors:** no `:pm-bind` on the component; a component without a
  `selection` list value.

  **Runtime:** `list.ts` (the selection, "all matching" over the read's
  filter).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :selectable,
    syntax: :flag,
    on: [:component],
    group: :lists,
    host: [:bind],
    runtime: ["list.ts"],
    doc: "The selection of a DataTable with `:pm-bind`: `table.selection`."

  alias PyroManiac.Template.Ash.Lists

  @impl true
  def check(d, node, env), do: Lists.check_select(d, node, env)

  # `:pm-bind`'s lowering reads it.
  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
