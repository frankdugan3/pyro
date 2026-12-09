defmodule PyroManiac.Directives.Column do
  @moduledoc """
  `:pm-column` makes a column of a field of the read's resource: its
  header (the field's label), its cell (the value as `pm_text` shows it),
  its sort and its filter.

      :pm-column={:field}

  The value is a field of the resource of the component's `:pm-read`, or a
  path (`{:recipe}` shows the record's label). An entry with content keeps
  it; a `:let` alone (for `:pm-inline-edit={update(r)}`) is not content.

  A number column is aligned to the end (unless the entry sets `align`),
  and takes the number options of `format/3`: `min_fraction={2}
  max_fraction={2}` shows `7.50`. `sortable={false}` and
  `filterable={false}` narrow what the resource exposes.

  **Where:** an entry of a DataTable (or a Gantt's `<:col>`) with
  `:pm-read`.

  **Companions:** `:pm-visibility`, `:pm-inline-edit`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <:col :pm-column={:batch_number} :let={b} label="Batch" :pm-visibility="always">
      <:col :pm-column={:volume} summary={:sum} />

  **Errors:** no `:pm-read` on the component; a field outside the
  resource's `expose`; a sort or a filter on a field that the surface does
  not sort or filter; a number option on a column that is not a number.

  **Runtime:** `list.ts` (the columns, their sort and filter), `format.ts`
  (the cells).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :column,
    on: [:slot_entry],
    group: :lists,
    companions: [:visibility, :"inline-edit"],
    runtime: ["list.ts", "format.ts"],
    doc: "A column of a field of the read's resource: `<:col :pm-column={:batch_number} />`."

  alias PyroManiac.Template.Ash.{Lists, Solid}

  import PyroManiac.Directive, only: [error: 2, parent?: 2]

  # The component's read checks its columns (`Lists.check_fields/4`).
  @impl true
  def check(%Directive{value: %{field: _}}, node, _env), do: {:ok, node}

  def check(%Directive{} = d, node, env) do
    if parent?(env, :read),
      do: {:ok, Lists.failed_column(node, d, env)},
      else:
        {:error,
         [
           error(
             d,
             "A `:pm-column` takes its field from the `:pm-read` of its component: `<DataTable :pm-read=\"batches <- Batch.read\"><:col :pm-column={:batch_number} /></DataTable>`."
           )
         ]}
  end

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
