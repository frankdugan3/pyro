defmodule PyroManiac.Directives.Input do
  @moduledoc """
  `:pm-input` binds the one nested record of a managed argument of the form
  (`manage_relationship` of a map, such as the address of a supplier).

      :pm-input={address <- :address}

  The value binds the nested record's values to a name: `address[:street]`
  is its field for `:pm-field`. The form keeps one nested record: an
  update's form reads it (when `manage_relationship` looks it up), and the
  form sends it as a map, once it is shown.

  **Where:** an element or a component inside `:pm-form`.

  **Example** (a supplier and its address):

      <FormGrid :pm-input={address <- :address}>
        <TextInput :pm-field={address[:street]} />
        <TextInput :pm-field={address[:city]} />
      </FormGrid>

  **Errors:** no form around it; an argument that is not a map managed by
  the action (a list of maps is `:pm-each-input`).

  **Runtime:** `form.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :input,
    on: [:element, :component],
    group: :actions,
    runtime: ["form.tsx"],
    doc:
      "Binds the one nested record of a managed map argument of the form: `:pm-input={address <- :address}`; `address[:street]` is its field."

  alias PyroManiac.Template.Ash.{Actions, SolidActions}

  @impl true
  def check(d, node, env), do: Actions.check_inputs(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidActions.lower(d, node, ctx)
end
