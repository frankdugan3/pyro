defmodule PyroManiac.Directives.Realtime do
  @moduledoc """
  `:pm-realtime` says how a read follows the changes of its resource on
  the server.

      :pm-realtime="create prepend, update replace, destroy remove"
      :pm-realtime="reload"
      :pm-realtime="notify"

  The value is the change per kind of action (`create` `prepend` or
  `append`, `update` `replace`, `destroy` `remove`), `reload` (the read
  runs again), or `notify`: the rows stay as they are (nothing moves under
  the user), and a notice says that the data changed, with Reload (the read
  runs again, on the same page). The changes of a burst make one notice,
  and a notice that shows takes the next changes. The read's `stale` is
  true until it runs again, for a template that shows its own banner
  (`refetch()` runs it). `reload` and `notify` can also be the change of one
  kind (`create notify, update replace, destroy remove`). The resource
  needs `realtime` in its `pyro_maniac` section (`PyroManiac.Resource`).

  **Where:** beside `:pm-read` or `:pm-get`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <KanbanBoard label="Batches by stage" :pm-lanes={:stage} moving_label="Moving"
        :pm-read="board <- Batch.read where {f}"
        :pm-realtime="create append, update replace, destroy remove">

  **Errors:** no read beside it; a resource without `realtime`; an
  unknown change; a `create` beside a `:pm-get`.

  **Runtime:** `realtime.ts`, `live.ts` (the channel), `read.ts` (the
  changes of the rows, and the notice of `notify`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :realtime,
    syntax: PyroManiac.Template.Ash.RealtimeSyntax,
    on: [:element, :component],
    group: :lists,
    host: [:read, :get],
    runtime: ["realtime.ts", "live.ts", "read.ts"],
    doc:
      "How a `:pm-read` follows the changes of its resource: `:pm-realtime=\"create prepend, update replace, destroy remove\"`, `reload`, or `notify` (a notice, with Reload)."

  alias PyroManiac.Template.Ash.{Live, SolidLive}

  @impl true
  def check(d, node, env), do: Live.check_realtime(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidLive.lower(d, node, ctx)
end
