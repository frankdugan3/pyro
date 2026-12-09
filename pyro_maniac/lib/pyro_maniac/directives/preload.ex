defmodule PyroManiac.Directives.Preload do
  @moduledoc """
  `:pm-preload` runs the reads of a closed node ahead of time: a read
  inside an `:if` (a tab's panel) otherwise runs only while its conditions
  hold.

      :pm-preload

  A flag.

  **Where:** the node with the `:if`, or the read's node.

  **Example** (Brewery, `pages/batch_page.ex`): the quality tab's read
  runs before the tab opens.

      <div :if={tab == "quality"} :pm-preload>

  **Errors:** none of its own.

  **Runtime:** the read's `enabled` (`read.ts`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :preload,
    syntax: :flag,
    on: [:element, :component, :slot_entry],
    group: :lists,
    runtime: ["read.ts"],
    doc:
      "Reads the content of a closed node (an `:if`, a tab) ahead: its reads run before it opens."

  # The reads inside the node read it (`PyroManiac.Template.Ash.Solid`).
  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
