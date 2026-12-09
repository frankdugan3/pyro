defmodule PyroManiac.Directives.Field do
  @moduledoc """
  `:pm-field` binds an input to a field of the form around it.

      :pm-field={:field}

  The value is an accepted attribute or argument of the form's action.
  The input gets its value, its change event, its label, its errors, its
  `required` and its options: an enum's values, a `belongs_to`'s records
  (its primary read, or `:pm-options`), an embedded type's fields. In a
  `:pm-each-input`, `line[:field]` binds a field of the row. In a Card in
  view mode, the input shows its value (`view`).

  **Where:** an input component (a `field` declaration) inside
  `:pm-form`, or inside a form fragment.

  **Companions:** `:pm-options`.

  **Example** (Brewery, `forms/batch_fields.ex`):

      <TextInput :pm-field={:batch_number} />
      <Select :pm-field={:stage} />

  **Errors:** no form around it; a field that the action does not accept;
  an input whose value type does not take the field's type.

  **Runtime:** `form.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :field,
    on: [:component],
    group: :actions,
    companions: [:options],
    runtime: ["form.tsx"],
    doc: "The input of a field of a form: `<TextInput :pm-field={:notes} />`."

  alias PyroManiac.Template.Ash.{Actions, Solid}

  @impl true
  def check(d, node, env), do: Actions.check_input(d, node, env)

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
