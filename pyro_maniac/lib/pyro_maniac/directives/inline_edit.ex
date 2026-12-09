defmodule PyroManiac.Directives.InlineEdit do
  @moduledoc """
  `:pm-inline-edit` edits a `:pm-column` cell in place with an update
  action of the row.

      :pm-inline-edit={action(row)}

  The value is a call of an exposed update action on the row of the
  entry's `:let`, which accepts the column's field. The cell becomes the
  field's input on Enter or a double click; Enter saves, Escape cancels.

  **Where:** an entry with `:pm-column` of a DataTable with `:pm-read`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <:col :pm-column={:brew_date} label="Brew day" :pm-inline-edit={schedule(b)} />

  **Errors:** no `:pm-column` on the entry; an action that does not accept
  the field; a call on another record than the row.

  **Runtime:** `edit.tsx` (`createEdits`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"inline-edit",
    on: [:slot_entry],
    group: :actions,
    host: [:column],
    runtime: ["edit.tsx"],
    doc: "An inline edit of a `:pm-column` column: `:pm-inline-edit={update(b)}`."

  alias PyroManiac.Template.Ash.{Actions, Solid}

  @impl true
  def check(d, node, env), do: Actions.check_edit(d, node, env)

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
