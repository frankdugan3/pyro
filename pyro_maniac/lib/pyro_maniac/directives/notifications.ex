defmodule PyroManiac.Directives.Notifications do
  @moduledoc """
  `:pm-notifications` fills a Notifications with the user's unread
  notifications, each opening the page of its subject
  (`PyroManiac.Template.Ash.Collab`).

      :pm-notifications={{[subject: Page], MyApp.Notification}}

  The value is the pages of the subjects by their kind, and the
  notification resource.

  **Where:** a Notifications.

  **Example** (Brewery, `shell.ex`):

      <Notifications :if={actor != nil}
        :pm-notifications={{[batch: BreweryWeb.BatchPage, shipment: BreweryWeb.ShipmentPage], Brewery.Production.Notification}} />

  **Errors:** a resource that is not a notification resource; a page
  without `route/0` or with other params than `id`.

  **Runtime:** `collab.ts` (`createNotifications`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :notifications,
    on: [:component],
    group: :collab,
    runtime: ["collab.ts"],
    doc:
      "Fills a Notifications with the user's unread notifications, each opening the page of its subject: `<Notifications :pm-notifications={{[batch: BatchPage], MyApp.Notification}} />`."

  alias PyroManiac.Template.Ash.{Collab, SolidCollab}

  @impl true
  def check(d, node, env), do: Collab.check_notifications(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidCollab.lower(d, node, ctx)
end
