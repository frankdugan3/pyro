defmodule PyroManiac.Directives.Steps do
  @moduledoc """
  `:pm-steps` is internal: `:pm-form` adds it to a Steps inside the form.
  Each Step's inputs show while it is current, and Next checks them.

      :pm-steps

  A flag.

  **Where:** a Steps inside `:pm-form` (added by the form).

  **Example** (Brewery, `forms/new_recipe_steps.ex`): a form fragment
  whose Steps the form of `:pm-run` takes; the app writes no `:pm-steps`.

      <Steps label="New recipe">
        <Step value="basics" label="The beer" description="The name and the style of the beer.">
          <TextInput :pm-field={:name} autofocus />

  **Errors:** a Steps whose Step has no input.

  **Runtime:** `form.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :steps,
    syntax: :flag,
    on: [:component],
    group: :actions,
    internal: true,
    runtime: ["form.tsx"],
    doc:
      "Steps of a form (added by the form to a Steps inside it): each Step's inputs show while it is current, and Next checks them."

  alias PyroManiac.Template.Ash.{Actions, SolidActions}

  @impl true
  def check(d, node, env), do: Actions.check_steps(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidActions.lower(d, node, ctx)
end
