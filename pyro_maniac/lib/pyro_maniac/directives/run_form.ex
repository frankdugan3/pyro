defmodule PyroManiac.Directives.RunForm do
  @moduledoc """
  `:pm-run-form` gives the inputs of the form that `:pm-run` opens.

      :pm-run-form={MyAppWeb.BatchFields}

  The value is a component with `form_fragment Resource, actions: [...]`
  (`PyroManiac.FormFragment`), whose inputs (`:pm-field`) the form
  renders instead of one input for each accepted field.

  **Where:** beside `:pm-run`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <MenuItem value="clone" icon="copy" :pm-run={clone(b)} :pm-open-in="modal" :pm-draft="recover"
        :pm-run-form={BatchFields}>Clone</MenuItem>

  **Errors:** no `:pm-run` beside it; a module that is not a form fragment;
  a fragment of another resource or action.

  **Runtime:** `form.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"run-form",
    on: [:element, :component],
    group: :actions,
    host: [:run],
    runtime: ["form.tsx"],
    doc: "The inputs of the form of `:pm-run`: `:pm-run-form={MyAppWeb.BatchFields}`."

  alias PyroManiac.Template.Ash.Actions

  @impl true
  def check(d, node, env), do: Actions.check_fragment(d, node, env)

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
