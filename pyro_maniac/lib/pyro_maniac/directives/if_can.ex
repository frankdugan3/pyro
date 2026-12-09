defmodule PyroManiac.Directives.IfCan do
  @moduledoc """
  `:pm-if-can` renders the node only when the actor may run an action.

      :pm-if-can={action(record)}

  The value is a call of an exposed action, as `:pm-run`'s, which it does
  not run: the policy is asked through AshTypescript (`Ash.can?` with
  `maybe_is: true`).

  **Where:** an element or a component.

  **Example** (Brewery, `pages/batch_page.ex`):

      <Section title="Danger zone" :pm-if-can={dump(batch)}>

  **Errors:** as `:pm-run`'s: an action that the resource does not expose,
  arguments of the wrong type.

  **Runtime:** `can.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"if-can",
    on: [:element, :component],
    group: :actions,
    runtime: ["can.ts"],
    doc: "Renders the node only when the actor may run the action: `:pm-if-can={advance(b)}`."

  alias PyroManiac.Template.Ash.{Actions, Solid}

  @impl true
  def check(d, node, env), do: Actions.check_can(d, node, env)

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
