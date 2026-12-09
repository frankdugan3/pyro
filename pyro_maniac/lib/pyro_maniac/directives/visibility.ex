defmodule PyroManiac.Directives.Visibility do
  @moduledoc """
  `:pm-visibility` says whether the user may hide a column of a DataTable.

      :pm-visibility="always"

  The value is `always` (always shown), `default` (shown, the user may
  hide it) or `optional` (hidden, the user may show it). The DataTable's
  `:pm-bind` keeps the user's choice.

  **Where:** an entry of a DataTable with `:pm-bind`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <:col :pm-column={:brewer} :pm-visibility="optional" />

  **Errors:** a DataTable without `:pm-bind`; a slot without `show`; a
  `show` that the template also sets.

  **Runtime:** `list.ts` (the columns' layout).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :visibility,
    syntax: PyroManiac.Template.Ash.VisibilitySyntax,
    on: [:slot_entry],
    group: :lists,
    host: [:bind],
    runtime: ["list.ts"],
    doc: "Whether the user can hide a column: `always`, `default` or `optional`."

  import PyroManiac.Directive, only: [error: 2, parent?: 2]

  @impl true
  def check(%Directive{value: {:visibility, _}}, node, _env), do: {:ok, node}

  def check(%Directive{} = d, node, env) do
    if parent?(env, :bind),
      do: {:ok, node},
      else:
        {:error,
         [
           error(
             d,
             "`:pm-visibility` belongs to a column of a DataTable with `:pm-bind`, which keeps the hidden columns."
           )
         ]}
  end

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
