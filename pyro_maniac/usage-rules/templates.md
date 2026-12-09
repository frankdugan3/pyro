# Pages: directives in `~PYRO` templates

A page is a `~PYRO` app component with a route (`route "/batches"`),
whose template reads and changes Ash resources through the directives of
`PyroManiac.Template.Ash`. The full list, with an example of each, is
`documentation/directives.cheatmd`; each directive's module
(`PyroManiac.Directives.Read`, ...) has its value, its errors and its
runtime. The guide is `documentation/templates.md`.

## Rules

- Directives start with `:pm-` (`:pm-read`, `:pm-run`); the handler and
  the functions with `pm_` (`pm_run(...)` in an `:on-*`, `pm_text(value)`,
  `pm_label(:field)`, `pm_action_of(form)`). Names without the prefix
  (`:read`, `:as`, `text(...)`) are compile errors.
- Generate the pages of a resource with `mix pyro_maniac.gen.page
  MyApp.Resource`, then change them.
- A page can use only what its resources `expose`: the compile error
  names the `expose` line to add. Do not widen the surface for a field
  that no page shows.
- Name resources and pages by the module's aliases (`alias
  MyApp.Production.Batch`).
- Show a record that the user edits in a `Card` with `:pm-form`: it shows
  the values, and Edit makes them a form. Use a `<form>` for a create.
- Never authorize in the template: a node with `:pm-run` renders only when
  the actor may run the action, `:pm-if-can` hides a node, and the
  policies decide.

## The directives you write most

```heex
<FilterBar :pm-bind="f" :pm-search-counts>
  <:search name="late" label="Late" :pm-where="late? == true" />
</FilterBar>
<DataTable label="Batches" :pm-bind="table" :pm-selectable :pm-read="
  batches <- Batch.read where {f} sort {table.sort}, -batch_number page {pager}
" :pm-realtime="create prepend, update replace, destroy remove">
  <:col :pm-column={:batch_number} :let={b}>
    <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>
  </:col>
  <:col :pm-column={:stage} :pm-inline-edit={update(b)} />
</DataTable>
<Pagination :pm-bind="pager" page_size={25} />

<Button :pm-run={create(Batch)} :pm-open-in="modal" :pm-run-form={BatchFields}>New batch</Button>
<MenuItem value="advance" :pm-run={advance(b)} :pm-confirm="Move it on?">Next stage</MenuItem>

<div :pm-get="batch <- Batch.read where id == {param(:id)}">
  <Card title="The batch" :pm-form={update(batch)} :pm-draft="recover">
    <TextInput :pm-field={:batch_number} />
    <Combobox :pm-field={:brewer_id} :pm-options="s <- Staff.read where active == true" />
  </Card>
</div>
```

## Value forms

- A query or a small language is quoted text: `:pm-read="..."`,
  `:pm-where="..."`, `:pm-to="BatchPage(id: {b.id})"`.
- A name or a choice is quoted: `:pm-bind="f"`, `:pm-open-in="modal"`,
  `:pm-draft="recover"`.
- An Elixir value is in braces: `:pm-run={advance(b)}`,
  `:pm-form={f <- update(b)}`, `:pm-column={:stage}`,
  `:pm-saved-filters={{:server, MyApp.FilterPreset}}`.
- A flag is bare: `:pm-selectable`, `:pm-preload`.
