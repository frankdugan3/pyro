defmodule PyroManiac.Directives.Tree do
  @moduledoc """
  `:pm-tree` nests the records of a TreeView's `:pm-read` by a `belongs_to`
  of their resource to itself.

      :pm-tree={:parent}

  A resource with `PyroManiac.Ordering` and a `parent` needs no
  `:pm-tree`: the check of the read adds it, with the Ordering's rank, and
  `:pm-reorder` moves the items. With `:pm-tree`, the read's `sort` orders
  the siblings, and the tree does not move its items (a read-only
  hierarchy).

  **Where:** a TreeView with `:pm-read`.

  **Example** (Brewery, `pages/ingredient_categories_page.ex`): a TreeView
  whose read the check makes a tree.

      <TreeView label="Ingredient categories" grid :pm-reorder :pm-realtime="reload"
        :pm-read="categories <- IngredientCategory.read" />

      <TreeView label="Locations" :pm-tree={:parent}
        :pm-read="locations <- Location.read sort name" />

  **Errors:** a field that is not a `belongs_to` of the resource to itself;
  a component that is not a tree; no `:pm-read`.

  **Runtime:** `views.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :tree,
    on: [:component],
    group: :boards,
    runtime: ["views.ts"],
    doc:
      "Nests the records of a TreeView's `:pm-read` by a `belongs_to` to the same resource: `<TreeView :pm-read=\"c <- Category.read sort name\" :pm-tree={:parent} />`."

  alias PyroManiac.Template.Ash.{Boards, SolidBoards}

  @impl true
  def check(d, node, env), do: Boards.check_tree(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
