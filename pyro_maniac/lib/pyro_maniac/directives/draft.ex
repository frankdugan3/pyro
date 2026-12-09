defmodule PyroManiac.Directives.Draft do
  @moduledoc """
  `:pm-draft` says what happens to the unsaved values of a form.

      :pm-draft="recover"

  The value is `recover` (the values are kept in the browser and come
  back when the form opens again), `guard` (leaving the form asks first)
  or `discard` (the default).

  **Where:** beside `:pm-run` (its form) or `:pm-form`.

  **Example** (Brewery, `pages/new_recipe_page.ex`):

      <form :pm-form={create(Recipe)} :pm-draft="guard">

  **Errors:** no `:pm-run` or `:pm-form` beside it; an unknown value.

  **Runtime:** `guard.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :draft,
    syntax: PyroManiac.Template.Ash.DraftSyntax,
    on: [:element, :component],
    group: :actions,
    host: [:run, :form],
    runtime: ["guard.ts"],
    doc:
      "The draft of a form (`:pm-run`, `:pm-form`): `recover` keeps it, `guard` asks before leaving, `discard`."

  alias PyroManiac.Template.Ash.Actions

  @impl true
  def check(d, node, env), do: Actions.check_draft(d, node, env)

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
