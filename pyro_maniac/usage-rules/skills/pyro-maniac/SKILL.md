---
name: pyro-maniac
description: Use this skill when defining or modifying PyroManiac extensions on Ash resources (Resource, KanBan, Ordering, FilterPresets), a PyroManiac.Navigation module, or a page: a ~PYRO template with the :pm- directives (:pm-read, :pm-run, :pm-form).
---

# PyroManiac

PyroManiac makes Ash resources ready for a UI: the surface of a resource
(`expose`), realtime, kanban boards, user-defined orders, saved filters,
bulk actions over RPC, and the navigation. Rendering lives in separate
libraries; the core package is render-agnostic by design.

The view DSL (`use PyroManiac`, `view`, `page`, `search`) is gone: pages
are `~PYRO` app components with a route, whose templates use the
directives of `PyroManiac.Template.Ash`.

## Pages

- Directives start with `:pm-` (`:pm-read`, `:pm-get`, `:pm-bind`,
  `:pm-run`, `:pm-form`, `:pm-field`, `:pm-to`); the handler and the
  functions with `pm_` (`:on-move={pm_run(...)}`, `pm_text(value)`,
  `pm_label(:field)`, `pm_action_of(form)`). Old names without the prefix
  are compile errors that name the new one.
- `documentation/directives.cheatmd` lists every directive with an
  example; `documentation/templates.md` walks through a page. Each
  directive's module (`PyroManiac.Directives.Run`) has its value and its
  errors.
- Start a resource's pages with `mix pyro_maniac.gen.page MyApp.Resource`.
- Values: a query or a small language is quoted (`:pm-read="b <-
  Batch.read where {f}"`), a name or a choice is quoted (`:pm-bind="f"`,
  `:pm-open-in="modal"`), an Elixir value is in braces
  (`:pm-run={advance(b)}`, `:pm-form={update(b)}`), a flag is bare
  (`:pm-selectable`).

```heex
<div :pm-get="batch <- Batch.read where id == {param(:id)}">
  <Button :pm-run={advance(batch)} :pm-confirm="Move it on?">Next stage</Button>
  <Card title="The batch" :pm-form={update(batch)} :pm-draft="recover">
    <TextInput :pm-field={:batch_number} />
  </Card>
</div>
```

## Non-negotiable rules

- **Never** import or reference renderer or web framework modules from
  PyroManiac extension code.
- **Spark DSL entity keyword options cannot be passed inline** when a `do`
  block is present: put the option inside the block.
- **DSL validations belong in transformers**, not verifiers. Validation
  tests use `assert_raise` + inline `defmodule`, which only catches errors
  raised during the transformer phase.
- **Every action interface is authorized with the scope.** No exceptions:
  never `authorize?: false` in UI code. A UI decides what it shows with
  `Ash.can?(subject, scope, maybe_is: true, run_queries?: false)` on the
  server, or with AshTypescript on a client. That answer is exact only when
  the strict check decides the policy: put the simple checks of the actor
  (a role, an active account) before the expression checks, and forbid an
  absent actor in a strict policy (`documentation/tutorials/policies.md`).

## Extensions on resources

### `PyroManiac.Resource` (required for any resource that a UI shows)

```elixir
pyro_maniac do
  default_label :name   # attribute, calculation, or aggregate
end
```

A verifier checks that `default_label` exists on the resource.

### `PyroManiac.KanBan` (optional, for kanban boards)

```elixir
kan_ban do
  lane :status              # required entity, exactly one — an enum/`one_of` attribute, or a `belongs_to`
  priority :kanban_priority # required atom — string (fractional index); auto-created
  move_action :move_card    # required atom — generated update action
  read_action :kanban_read  # required atom — generated read action
  per_lane 20               # default 20
  count? false              # default false; `true` adds count queries per lane
end

# dynamic lanes (a `belongs_to`); these options on an attribute lane: compile error
lane :stage do
  read_action :read         # default: the primary read of the lane resource (required)
  create_action :create     # default: the primary create, else none; `false`: off
  update_action :update     # default: the primary update, else none; `false`: off
  destroy_action :destroy   # default: the primary destroy, else none; `false`: off
  move_action :move         # moves the lanes; default: the move of an ordered lane resource, else none; `false`: off
  sort "position"           # default: the rank of an ordered lane resource
end
```

The transformer auto-generates the priority attribute, `move_action`,
and `read_action` if not already present. A page renders the board with `:pm-lanes` on a
KanbanBoard beside its `:pm-read` (`<KanbanBoard :pm-read="b <- Batch.read"
:pm-lanes={:stage}>`), which takes the lanes and the move action from the
`kan_ban` section. An existing action with the name of `move_action` or
`read_action` is a compile error. The order uses the shared ordering setup
of `PyroManiac.Ordering`.

Static lanes are the values of an attribute. Dynamic lanes are the records
of the destination of a `belongs_to` lane: the cards are ordered by its
foreign key (`PyroManiac.KanBan.Info.lane_attribute!/1`), and a card with a
`nil` foreign key is in "No lane". `PyroManiac.KanBan.Info.lanes/2` reads
the lanes (`query:` for the lanes of one scope, such as one project).
The lane actions are resolved at compile time on the lane resource: a
named action that it does not have, or of another type, is a compile
error. `PyroManiac.KanBan.Info.lane_action/2` gives each one (`nil`: the
board does not add, edit, delete, or move lanes). The `move_action` of the
`lane` moves the lanes; the `move_action` of the `kan_ban` section moves
the cards.

### `PyroManiac.KanBan.Lanes` (optional, a resource of dynamic lanes)

```elixir
kan_ban_lanes do
  scope :project_id   # optional — each project has its own lanes
  position :position  # default :position — the rank attribute
  move_action :move   # default :move — the update action that moves a lane
end
```

Adds (unless present) `id`, `name`, `decoration`, the ordering of the
lanes, and the primary `read`, `create`, `update`, `destroy` actions, plus
the move action. Create and update accept `name`, `decoration`, and the
`scope`.

### `PyroManiac.Ordering` (optional, a user-defined order)

```elixir
ordering do
  attribute :position         # required: the rank (:string, COLLATE "C"); auto-created
  scope :recipe_id            # optional: records with their own order
  algorithm :fractional_index # default
  move_action :move           # default; generated update action
end
```

Adds the rank attribute, a unique index (scope, rank), the rank of a new
record (end of its scope), and the move action (context
`:order_target_id`, `:order_position` `"before"`/`"after"`/`"last"`). The
rank is computed in Postgres (`PyroManiac.KanBan.PostgresExtension`
version 3 in the `installed_extensions` of the repo).
`PyroManiac.Ordering.Info.ordering/1` reads it (also for a kanban
resource).

### `PyroManiac.FilterPresets` (optional, the saved filters of a list)

```elixir
filter_presets do
  owner MyApp.User            # belongs_to :owner, related to the actor on create
end
```

Adds `id`, `name`, `page`, `view`, `filter` (map), `sort`, `inputs` (map),
`interactive?`, `shared?`, the timestamps, and the actions `read`,
`create`, `update`, `destroy`, and `for_page` (argument `page`). Its
policies control who reads and shares the presets.

## Navigation

## Navigation

`use PyroManiac.Navigation` declares the app's nav tree. Each `item`
must have **exactly one** of `page`, `module`, or `href`. A `page` item has
no `path` (a compile error): it opens the route of its page, a module that
exports `route/0` (`PyroManiac.Navigation.Page`; a route without
parameters, `:id`, `*glob`) and optionally `authorize_with/0`
(`{resource, read_action}`, checked with `Ash.can?/3`). A `module` item
requires `path`; an `href` item has none. Groups are not part of a route.
No two routes overlap (`"/recipes/:id"` overlaps `"/recipes/new"`). The
`command_palette` section has `command :name` entities with exactly one
target: `page` (an optional `path` starts with its route), `module` +
`path`, or `href`. Renderers read the compiled tree with
`PyroManiac.Navigation.Info`.

## Runtime helpers

- `PyroManiac.Resource.Info`, `PyroManiac.KanBan.Info`,
  `PyroManiac.Ordering.Info`, `PyroManiac.Navigation.Info`.
- `PyroManiac.Info`: resource helpers (`default_label_load/1`,
  `field_label/1`, `enum_options_for/2`, `decorations/0`).
- `PyroManiac.ListState` (the state of a list: filter, sort, search, page),
  `PyroManiac.FilterChips`, `PyroManiac.Surface` (`restrict_filter/3`,
  `restrict_sort_input/3`), `PyroManiac.Bulk` and `PyroManiac.Bulk.Rpc`,
  `PyroManiac.Types` (Ash types as template types).

Do not read persisted Spark keys directly; they are internal.
