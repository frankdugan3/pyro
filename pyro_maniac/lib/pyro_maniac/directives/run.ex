defmodule PyroManiac.Directives.Run do
  @moduledoc """
  `:pm-run` runs an action on the node's event (a Button's click, a
  MenuItem's select).

      :pm-run={action(record)}
      :pm-run={create(Resource)}
      :pm-run={bulk(action, table.selection)}
      :pm-run={export(Resource.read)}

  The value is a call of an exposed action (`PyroManiac.Resource`'s
  `expose`): an action of a record (`advance(b)`), a create of a resource
  (`create(Batch)`), a bulk action over a DataTable's selection
  (`bulk(retire, table.selection)`), `add(:lines)` and `remove(line)` in a
  `:pm-each-input`, or `export(...)` and `import(...)` of a read
  (`PyroManiac.Template.Ash.Grouped`). An action with inputs opens its
  form (a modal, or `:pm-open-in`), with the inputs of `:pm-run-form` or
  one for each accepted field. The node renders only when the actor may
  run the action, and its result is predicted in the reads
  (`PyroManiac.Template.Ash.Prediction`).

  **Where:** an element or a component with an event.

  **Companions:** `:pm-confirm`, `:pm-draft`, `:pm-open-in`, `:pm-run-form`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <Button :pm-run={create(Batch)} :pm-open-in="modal" :pm-draft="recover"
        :pm-run-form={BatchFields} variant={:solid} :shortcut="new_batch: N">New batch</Button>
      <MenuItem value="advance" icon="arrow-right" :pm-run={advance(b)}
        :pm-confirm="Move the batch to its next stage?">Next stage</MenuItem>

  **Errors:** an action that the resource does not expose; arguments of
  the wrong type; a node without an event; a bulk action without
  `bulk?: true`.

  **Runtime:** `action.tsx` (`createAction`), `form.tsx` (the form),
  `optimistic.ts` (the prediction), `grouped.tsx` (export and import).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :run,
    on: [:element, :component],
    group: :actions,
    companions: [:confirm, :draft, :"open-in", :"run-form"],
    runtime: ["action.tsx", "form.tsx", "optimistic.ts", "grouped.tsx"],
    doc:
      "Runs an action on the node's event: `:pm-run={advance(b)}`, `:pm-run={create(Batch)}`, `:pm-run={bulk(advance, table.selection)}`. An action with inputs opens its form."

  alias PyroManiac.Template.Ash.{Actions, Commands, Grouped, Solid, SolidGrouped}

  @impl true
  def check(%Directive{value: %Expr{quoted: {fun, _, args}}} = d, node, env)
      when fun in [:export, :import] and is_list(args),
      do: Grouped.check_transfer(d, node, env)

  def check(%Directive{value: %Grouped.Transfer{}} = d, node, env),
    do: Grouped.check_transfer(d, node, env)

  def check(d, node, env), do: d |> Actions.check_run(node, env) |> Commands.check(d, env)

  @impl true
  def solid(%Directive{value: %Grouped.Transfer{}} = d, node, ctx),
    do: SolidGrouped.lower(d, node, ctx)

  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)
end
