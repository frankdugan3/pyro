defmodule PyroManiac.Directives.EachInput do
  @moduledoc """
  `:pm-each-input` repeats the node for each row of a managed argument of
  the form (`manage_relationship`).

      :pm-each-input={row <- :argument}

  The value binds a row to a name: `row[:field]` is a row's field for
  `:pm-field`; `:pm-run={add(:argument)}` adds a row and
  `:pm-run={remove(row)}` removes one.

  **Where:** an element or a component inside `:pm-form`.

  **Example** (Brewery, `pages/new_shipment_page.ex`):

      <div :pm-each-input={line <- :lines} data-line>

  **Errors:** no form around it; an argument that is not a list of maps
  managed by the action.

  **Runtime:** `form.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"each-input",
    on: [:element, :component],
    group: :actions,
    runtime: ["form.tsx"],
    doc:
      "Repeats the node for each row of a managed argument of the form: `:pm-each-input={line <- :lines}`; `line[:kegs]` is a row's field, `:pm-run={add(:lines)}` and `:pm-run={remove(line)}` change the rows."

  alias PyroManiac.Template.Ash.{Actions, SolidActions}

  @impl true
  def check(d, node, env), do: Actions.check_inputs(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidActions.lower(d, node, ctx)
end
