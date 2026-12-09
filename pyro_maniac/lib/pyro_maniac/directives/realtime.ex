defmodule PyroManiac.Directives.Realtime do
  @moduledoc """
  `:pm-realtime` says how a read follows the changes of its resource on
  the server.

      :pm-realtime="create prepend, update replace, destroy remove"
      :pm-realtime="reload"

  The value is the change per kind of action (`create` `prepend` or
  `append`, `update` `replace`, `destroy` `remove`), or `reload` (the read
  runs again). The resource needs `realtime` in its `pyro_maniac` section
  (`PyroManiac.Resource`).

  **Where:** beside `:pm-read` or `:pm-get`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <KanbanBoard label="Batches by stage" :pm-lanes={:stage} moving_label="Moving"
        :pm-read="board <- Batch.read where {f}"
        :pm-realtime="create append, update replace, destroy remove">

  **Errors:** no read beside it; a resource without `realtime`; an
  unknown change.

  **Runtime:** `realtime.ts`, `live.ts` (the channel).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :realtime,
    syntax: PyroManiac.Template.Ash.RealtimeSyntax,
    on: [:element, :component],
    group: :lists,
    host: [:read, :get],
    runtime: ["realtime.ts", "live.ts"],
    doc:
      "How a `:pm-read` follows the changes of its resource: `:pm-realtime=\"create prepend, update replace, destroy remove\"`, or `reload`."

  alias PyroManiac.Template.Ash.{Live, SolidLive}

  @impl true
  def check(d, node, env), do: Live.check_realtime(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidLive.lower(d, node, ctx)
end
