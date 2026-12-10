defmodule PyroManiac.Directives.Get do
  @moduledoc """
  `:pm-get` reads one record for the node's subtree, which renders once the
  record is found.

      :pm-get="b <- Resource.action where id == {...}"

  The value is a query (`PyroManiac.Template.Ash.Query`) with a source and
  a `where` that sets the primary key or an identity with `==`, and an
  optional `load` (as `PyroManiac.Directives.Read`); it takes no `sort` and
  no `page`. The name is the record in the subtree; it is not
  bound in the whole template.

  **Where:** an element or a component.

  **Companions:** `:pm-realtime` (`update replace, destroy remove`).

  **Example** (Brewery, `pages/batch_page.ex`):

      <div :pm-get="batch <- Batch.read where id == {param(:id)}">

  **Errors:** a `where` that does not set a key with `==`; a `sort`, a
  `page` or a `limit`; a field or an action outside the resource's
  `expose`.

  **Runtime:** `createGet` (`read.ts`). A record that a list opens in a
  layer has Previous and Next (K, J) through the list's rows
  (`PyroManiac.Template.Ash.Commands`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :get,
    syntax: PyroManiac.Template.Ash.GetSyntax,
    on: [:element, :component],
    group: :lists,
    companions: [:realtime],
    runtime: ["read.ts"],
    doc: "Reads one record for the subtree: `:pm-get=\"batch <- Batch.read where id == {id}\"`."

  alias PyroManiac.Directives.Read
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Check, Commands, Query, Solid}

  @impl true
  def check(%Directive{value: %Query{} = q} = d, node, env) do
    with {:ok, q} <- Check.query(q, env) do
      hidden = Ash.hidden(d)
      node = node |> Extension.put(%{d | value: q}) |> Read.when_found(hidden, d)

      Commands.check(
        {:ok, node, %{q.name => q.resolved.record, hidden => Ash.get_state()}},
        d,
        env
      )
    end
  end

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
