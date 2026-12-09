defmodule PyroManiac.Directives.Reorder do
  @moduledoc """
  `:pm-reorder` moves the items of a TreeView over a tree's `:pm-read`
  with the ordering's move action (`PyroManiac.Ordering` with a
  `parent`): a drop before, after or inside another item, also from the
  keyboard.

      :pm-reorder

  A flag.

  **Where:** a TreeView with `:pm-read` of a resource with
  `PyroManiac.Ordering` and a `parent`.

  **Example** (Brewery, `pages/ingredient_categories_page.ex`):

      <TreeView label="Ingredient categories" grid :pm-reorder :pm-realtime="reload"
        :pm-read="categories <- IngredientCategory.read" />

  **Errors:** no tree read; a resource without an ordering's move action
  over RPC.

  **Runtime:** `views.ts`, `read.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :reorder,
    syntax: :flag,
    on: [:component],
    group: :boards,
    runtime: ["views.ts", "read.ts"],
    doc:
      "Moves the items of a TreeView over a tree's `:pm-read` with the ordering's move action (`PyroManiac.Ordering` with a `parent`): a drop before, after or inside another item, also from the keyboard."

  alias PyroManiac.Template.Ash.{Boards, SolidBoards}

  @impl true
  def check(%Directive{value: %{rpc: _}}, node, _env), do: {:ok, node}
  def check(d, node, env), do: Boards.check_reorder(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidBoards.lower(d, node, ctx)
end
