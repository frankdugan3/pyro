# Pages with directives

A page of a PyroManiac app is a `~PYRO` app component: a Pyro component
with a route, whose template reads and changes the app's Ash resources
through the directives of `PyroManiac.Template.Ash`. A directive is an
attribute that starts with `:pm-` (`:pm-read`, `:pm-run`); the handler and
the functions start with `pm_` (`pm_run(...)`, `pm_text(...)`). The
compiler types each directive against the resources and their surface
(`expose`), so a field or an action that a page may not use is a compile
error that says what to add.

This guide walks through Brewery's batches page
(`demos/brewery/lib/brewery_web/pages/batches_page.ex`). The
[cheatsheet](directives.cheatmd) lists every directive, and each
directive's module (`PyroManiac.Directives.Read`, ...) has its value, its
errors and its runtime.

## The component

```elixir
defmodule BreweryWeb.BatchesPage do
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, FilterPreset}
  alias BreweryWeb.{BatchComments, BatchFields, BatchPage, RecipePage, StageProgress}

  component :batches_page do
    route "/batches"
    title("Batches")
    authorize_with(Batch)

    template ~PYRO"""
    ...
    """
  end
end
```

`BreweryWeb.UI` is the app (`PyroManiac.App`): its components, its
template extensions (`PyroManiac.Template.Ash`) and its actor. The
resources and the pages that the template names are aliases of the
module.

## Reading records

```heex
<DataTable label="Batches" :pm-bind="table" :pm-selectable :pm-read="
  batches <- Batch.read
    where {f}
    sort {table.sort}, -batch_number
    page {pager}
" :pm-realtime="create prepend, update replace, destroy remove">
  <:col :pm-column={:batch_number} :let={b} label="Batch" :pm-visibility="always">
    <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>
  </:col>
  <:col :pm-column={:brew_date} label="Brew day" :pm-inline-edit={schedule(b)} />
  <:col :pm-column={:volume} summary={:sum} />
</DataTable>
```

- `:pm-read` reads the records of `Batch.read` and fills the table's
  rows. The query takes the FilterBar's filter (`where {f}`), the table's
  sort and the pager's page; the fields to load are what the template
  reads of the rows. `batches` is the read's state in the whole template
  (`batches.count`, `batches.loading`).
- `:pm-realtime` follows the changes of the resource: a created batch is
  prepended, an updated one replaced, a destroyed one removed.
- `:pm-column` makes a column of a field: its header, its cell, its sort
  and its filter. An entry with a `:let` keeps its own content.
- `:pm-visibility` says whether the user may hide the column;
  `:pm-inline-edit` edits the cell in place with an update action.

`:pm-get` reads one record for a subtree, and is how a record page starts:
`<div :pm-get="batch <- Batch.read where id == {param(:id)}">`.

## Values in the URL

```heex
<FilterBar :pm-bind="f" :pm-saved-filters={{:server, FilterPreset}} :pm-search-counts>
  <:search name="late" label="Late" :pm-where="late? == true" />
</FilterBar>
<Tabs label="Views" :pm-bind="view">
<Pagination :pm-bind="pager" page_size={25} />
```

`:pm-bind` names a component's values in the whole template and keeps
them in the URL: the filter (`f`), the table's sort and columns
(`table`), the page (`pager`), and the tab of Tabs (`view`, a string, as
in `:if={view == "board"}`). `:pm-saved-filters` saves the filters, and
`:pm-search-counts` counts the records of each quick search.

## Running actions

```heex
<Button :pm-run={create(Batch)} :pm-open-in="modal" :pm-draft="recover"
  :pm-run-form={BatchFields} variant={:solid} :shortcut="new_batch: N">New batch</Button>
<MenuItem value="advance" icon="arrow-right" :pm-run={advance(b)}
  :pm-confirm="Move the batch to its next stage?">Next stage</MenuItem>
<Button :pm-run={bulk(advance, table.selection)}>Next stage</Button>
```

`:pm-run` runs an action on the node's event. An action with inputs opens
its form, with the inputs of `:pm-run-form` (a form fragment), in a modal
(`:pm-open-in`); `:pm-draft="recover"` keeps the unsaved values. A node
with `:pm-run` renders only when the actor may run the action, and its
result shows at once (the prediction), before the server answers.

A form on the page itself is `:pm-form`, with an input for each field
(`:pm-field`). On a Card, the record shows in view mode, and Edit makes
it the form: each input shows its value until then, Save runs the
action, and while someone else edits the record, Edit waits. `E` presses
Edit from anywhere on the page. After a while without input (15 minutes,
or `:pm-edit-idle="30m"`) the Card asks, and a minute later ends the edit
and keeps the changes as a draft.

```heex
<Card title="The shipment" :pm-form={update(shipment)} :pm-draft="recover">
  <TextInput :pm-field={:number} />
</Card>
<form :pm-form={form <- create(Shipment)} :pm-draft="recover">
```

## Boards, calendars and schedules

```heex
<KanbanBoard label="Batches by stage" :pm-lanes={:stage} moving_label="Moving"
  :pm-read="board <- Batch.read where {f}">
<Calendar label="Brew days" :pm-visible-range={{:brew_date, :package_date}}
  :pm-read="brews <- Batch.read where {f}" :pm-realtime="reload"
  :on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}>
```

`:pm-lanes` groups the read into the board's lanes and moves a card with
the board's move action. `:pm-visible-range` reads only the days that the
calendar shows. `pm_run(...)` in an `:on-*` runs an action on the record
of the event's detail.

## Who else is here

```heex
<AvatarStack :pm-presence={:page} />
<AvatarStack :pm-presence={b} />
```

`:pm-presence` shows the other users on the page or on a record.
`:pm-comments`, `:pm-activity` and `:pm-notifications` add a record's
thread, its history and the user's notifications.

## Errors

Each directive checks its value at compile time against the resource and
its surface, and an error points at the character it is about:

```
lib/brewery_web/pages/batches_page.ex:62: Batch has no public field `nope`.
```

An old name (from before the prefix) is an error that names the new one
(`` `:as` is now `:pm-bind`. ``).
