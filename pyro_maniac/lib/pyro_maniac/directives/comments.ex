defmodule PyroManiac.Directives.Comments do
  @moduledoc """
  `:pm-comments` fills a Comments with the thread of a record, and posts,
  edits and deletes its comments, or fills a Timeline with them as events
  (`PyroManiac.Template.Ash.Collab`).

      :pm-comments={record}
      :pm-comments={{record, MyApp.Comment}}

  The value is a record; the comment resource is found by a `has_many` of
  the record's resource, or named.

  **Where:** a Comments or a Timeline.

  **Example** (Brewery, `pages/batch_comments.ex`):

      <Comments label={"Comments on " <> batch.batch_number} :pm-comments={{batch, Brewery.Production.Comment}} />

  **Errors:** no comment resource; a comment resource without the
  actions over RPC; a component that is neither.

  **Runtime:** `collab.ts` (`createComments`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :comments,
    on: [:component],
    group: :collab,
    runtime: ["collab.ts"],
    doc:
      "Fills a Comments with the thread of a record, and posts, edits and deletes its comments (`<Comments label=\"Comments\" :pm-comments={batch} />`), or a Timeline with them as events. The comment resource is found by a `has_many` of the record's resource, or named: `:pm-comments={{batch, MyApp.Comment}}`."

  alias PyroManiac.Template.Ash.{Collab, SolidCollab}

  @impl true
  def check(d, node, env), do: Collab.check_comments(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidCollab.lower(d, node, ctx)
end
