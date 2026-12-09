defmodule PyroManiac.Directives.Activity do
  @moduledoc """
  `:pm-activity` fills a Timeline with the activity of a record, oldest
  first: its changes (AshPaperTrail versions: who ran which action and
  what changed, by the labels of the fields and of the enum values), its
  files (AshStorage attachments) and its comments
  (`PyroManiac.Template.Ash.Collab`).

      :pm-activity={record}
      :pm-activity={{record, MyApp.Comment}}

  The value is a record, optionally with its comment resource.

  **Where:** a Timeline.

  **Example** (Brewery, `pages/batch_page.ex`):

      <Timeline label="Activity" :pm-activity={batch} />

  **Errors:** a resource without AshPaperTrail; an attachment resource
  without a public `inserted_at`; a component that is not a Timeline.

  **Runtime:** `collab.ts` (`createActivity`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :activity,
    on: [:component],
    group: :collab,
    runtime: ["collab.ts"],
    doc:
      "Fills a Timeline with the activity of a record, oldest first: its changes (AshPaperTrail versions), its files (AshStorage attachments) and its comments: `<Timeline label=\"Activity\" :pm-activity={batch} />`, or `:pm-activity={{batch, MyApp.Comment}}`."

  alias PyroManiac.Template.Ash.{Collab, SolidCollab}

  @impl true
  def check(d, node, env), do: Collab.check_activity(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidCollab.lower(d, node, ctx)
end
