defmodule PyroManiac.Directives.Confirm do
  @moduledoc """
  `:pm-confirm` is the question that `:pm-run` asks before it runs.

      :pm-confirm="Delete it?"
      :pm-confirm={question}

  The value is a text (a msgid of the domain `pyro_maniac`, translated),
  or an expression of a text or nil (nil asks nothing).

  **Where:** beside `:pm-run`.

  **Example** (Brewery, `pages/recipes_page.ex`):

      <Button :pm-run={bulk(retire, table.selection)}
        :pm-confirm="Retire the selected recipes? Their batches stay.">Retire</Button>

  **Errors:** a value that is not a text or nil.

  **Runtime:** `action.tsx` (`askConfirm`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :confirm,
    syntax: :value,
    text: true,
    on: [:element, :component],
    group: :actions,
    host: [:run],
    runtime: ["action.tsx"],
    doc:
      "The question that `:pm-run` asks first: `:pm-confirm=\"Delete it?\"`, or an expression (nil asks nothing)."

  alias PyroManiac.Template.Ash.Actions

  @impl true
  def check(d, node, env), do: Actions.check_confirm(d, node, env)

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
