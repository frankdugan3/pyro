defmodule PyroManiac.Directives.Presence do
  @moduledoc """
  `:pm-presence` fills a component's `collection` with the other users on
  a record, or on the page.

      :pm-presence={record}
      :pm-presence={:page}

  The value is a record of a resource with `realtime`
  (`PyroManiac.Resource`), or `:page`. The users come from Phoenix
  Presence on the record's topic; nothing is stored.

  **Where:** a component with a `collection` of users (an AvatarStack).

  **Example** (Brewery, `pages/batches_page.ex` and
  `pages/recipes_page.ex`):

      <AvatarStack :pm-presence={:page} />
      <AvatarStack :pm-presence={r} />

  **Errors:** a record of a resource without `realtime`; a component
  without a collection; a collection that the template also sets.

  **Runtime:** `live.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :presence,
    on: [:component],
    group: :collab,
    runtime: ["live.ts"],
    doc:
      "Fills a component's `collection` with the other users on a record (`<AvatarStack :pm-presence={batch} />`), or on the page (`<AvatarStack :pm-presence={:page} />`)."

  alias PyroManiac.Template.Ash.{Live, SolidLive}

  @impl true
  def check(d, node, env), do: Live.check_presence(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidLive.lower(d, node, ctx)
end
