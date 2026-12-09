defmodule PyroManiac.Directives.Call do
  @moduledoc """
  `:pm-call` binds the result of a generic action of the app in the whole
  template, run through RPC with the actor's scope (nil until the call
  answers). It is the escape of the caps of grouped numbers
  (`PyroManiac.Template.Ash.Call`).

      :pm-call="name <- Resource.action(args)"

  The value is a name, `<-`, and a generic action of a resource with its
  arguments (`{...}` holes). The result is typed by the action's
  `returns`.

  **Where:** an element or a component.

  **Example** (Brewery, `pages/today_page.ex`):

      <Metric label="Tanks ready" icon="check-circle" :pm-call="ready <- Tank.count_ready" value={ready} />

  **Errors:** an action that is not generic or not exposed; arguments of
  the wrong type; a name that another binding takes.

  **Runtime:** `call.ts` (`createCall`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :call,
    syntax: PyroManiac.Template.Ash.CallSyntax,
    on: [:element, :component],
    group: :dashboards,
    runtime: ["call.ts"],
    doc:
      "The result of a generic action of the app, run with the actor's scope, bound in the whole template (nil until the call answers): `:pm-call=\"stats <- Batch.stats\"` (`{stats.late}`), `:pm-call=\"n <- Batch.stats(days: {d})\"`."

  alias PyroManiac.Template.Ash.{SolidCall}
  alias PyroManiac.Template.Ash.Call, as: Calls

  @impl true
  def check(d, node, env), do: Calls.check(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidCall.lower(d, node, ctx)

  @impl true
  def bound(:solid, d), do: SolidCall.bound(d)
  def bound(_target, _d), do: %{}
end
