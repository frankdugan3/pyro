defmodule PyroManiac.Directives.Workflow do
  @moduledoc """
  `:pm-workflow` writes a Step for each state of a record's state machine
  (AshStateMachine or AshWorkflow), in the order of the main line, with
  the record's state current (`PyroManiac.Template.Ash.Workflow`).

      :pm-workflow={record}

  The value is a record of a resource with a state machine.

  **Where:** a Steps.

  **Example** (Brewery, `pages/recipe_page.ex`):

      <Steps label="Status" :pm-workflow={recipe} />

  **Errors:** a record of a resource without a state machine; a component
  that is not a Steps; a Steps with children of its own.

  **Runtime:** none: the check writes the Steps.

  **LiveView:** lowered (the Steps that the check writes).
  """
  use PyroManiac.Directive,
    name: :workflow,
    on: [:component],
    group: :pages,
    doc:
      "Fills a Steps with the states of a record's state machine, its state current: `<Steps label=\"Status\" :pm-workflow={recipe} />`."

  alias PyroManiac.Template.Ash.Workflow

  @impl true
  def check(d, node, env), do: Workflow.check(d, node, env)

  # The check wrote the steps.
  @impl true
  def solid(_d, node, _ctx), do: %{node: node}

  @impl true
  def live_view(_d, node, _ctx), do: %{node: node}
end
