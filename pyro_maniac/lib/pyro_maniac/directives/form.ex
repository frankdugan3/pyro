defmodule PyroManiac.Directives.Form do
  @moduledoc """
  `:pm-form` makes a form of an action: its inputs (`:pm-field`), its
  submit, its errors and its draft.

      :pm-form={action(record)}
      :pm-form={create(Resource)}
      :pm-form={f <- update(record)}

  The value is a call of an exposed create or update action, as
  `:pm-run`'s, optionally named with `<-`. The form's values are `form` in
  the subtree (or the name): `form[:field]`, `form.valid`, `form.errors`,
  `pm_action_of(form)`. On a `<form>` the submit runs the action.

  On a component that edits a record in place (its `editable`
  declaration, as `Pyro.Components.Card` has), the component shows the
  record in view mode: each `:pm-field` input inside it, in a form
  fragment too, shows its value (`view`), and the values follow the
  record as it changes. Edit shows while the actor may run the action;
  it makes the inputs a form, and Save runs the action (shown at once,
  as `:pm-run`'s), Cancel leaves the changes. A change by someone else
  during the edit shows a notice with Reload. With the component's
  `presence`, Edit is blocked while someone else edits the record (a
  soft lock, from presence); of two who start at once, the first keeps
  editing, and the other's changes stay as a draft. An edit without
  input for 15 minutes asks "Still editing?", and ends a minute later.

  **Where:** a `<form>`, or a component (a Card).

  **Companions:** `:pm-draft`; the inputs inside it take `:pm-field`, rows
  of a managed argument `:pm-each-input`, a Steps inside it `:pm-steps`.

  **Example** (Brewery, `pages/shipment_page.ex`): the shipment in a
  Card, which Edit makes a form.

      <Card title="The shipment" :pm-form={update(shipment)} :pm-draft="recover">

  **Errors:** a call that is not a create or an update; an action that
  the resource does not expose; a name that is not a variable.

  **Runtime:** `form.tsx`, `guard.ts` (the draft), `live.ts` (a Card's
  changes and its editors).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :form,
    on: [:element, :component],
    group: :actions,
    companions: [:draft, :"edit-idle"],
    runtime: ["form.tsx", "guard.ts"],
    doc:
      "A form of an action: `<form :pm-form={update(b)}>`; its values are `form` in the subtree (`:pm-form={f <- update(b)}` names them)."

  alias PyroManiac.Template.Ash.{Actions, Solid}

  import PyroManiac.Directive, only: [error: 2]

  @impl true
  def check(%Directive{value: %{call: _}} = d, node, env), do: Actions.check_form(d, node, env)

  def check(%Directive{value: %Expr{} = e} = d, node, env) do
    case named(e) do
      {:ok, value} ->
        Actions.check_form(%{d | value: value}, node, env)

      :error ->
        {:error,
         [
           error(
             d,
             "`:pm-form` is a call of an action, optionally named: `:pm-form={update(batch)}` or `:pm-form={f <- update(batch)}`."
           )
         ]}
    end
  end

  # `{f <- update(b)}` or `{update(b)}`: the name of the values and the call.
  defp named(%Expr{quoted: {:<-, _, [{name, _, ctx}, call]}} = e)
       when is_atom(name) and is_atom(ctx),
       do: {:ok, %{name: name, call: sub(e, call)}}

  defp named(%Expr{quoted: {fun, _, args}} = e) when is_atom(fun) and is_list(args),
    do: {:ok, %{name: :form, call: e}}

  defp named(_e), do: :error

  defp sub(e, quoted) do
    meta = if is_tuple(quoted), do: elem(quoted, 1), else: []

    %{
      e
      | quoted: quoted,
        source: Macro.to_string(quoted),
        line: meta[:line] || e.line,
        column: meta[:column] || e.column
    }
  end

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
