defmodule PyroManiac.Directives.Tree do
  @moduledoc """
  `:pm-tree` is internal: the check of a `:pm-read` on a TreeView adds it
  for a resource with `PyroManiac.Ordering` and a `parent`, and the read's
  lowering fills the TreeView's items as a tree.

  An app does not write it.

  **Where:** a TreeView with `:pm-read`.

  **Example** (Brewery, `pages/ingredient_categories_page.ex`): a TreeView
  whose read the check makes a tree.

      <TreeView label="Ingredient categories" grid :pm-reorder :pm-realtime="reload"
        :pm-read="categories <- IngredientCategory.read" />

  **Errors:** none of its own.

  **Runtime:** `views.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :tree,
    on: [:component],
    group: :boards,
    internal: true,
    listed: false,
    runtime: ["views.ts"],
    doc: "The tree of a TreeView's `:pm-read` (added by the read)."

  alias PyroManiac.Template.Ash.SolidBoards

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
