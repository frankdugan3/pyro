# Overview

A renderer turns PyroManiac into a UI. PyroManiac prepares the Ash
resources (their surface, realtime, kanban boards, user-defined orders,
saved filters, bulk actions) and the navigation; it renders nothing. The
renderer guides are the contract: for each feature, the rules that a
renderer obeys and the functions that give it what it needs.

The view DSL is gone: the pages of an app are `~PYRO` app components,
whose templates use the `:pm-` directives of `PyroManiac.Template.Ash`
([Pages with directives](../templates.md)). A page that the navigation
opens has `route/0` (`PyroManiac.Navigation.Page`).

## The guides

| Renderer guide | Covers | Tutorial |
|---|---|---|
| [Navigation](renderer-navigation.md) | The navigation tree, its authorization, and the command palette. | [Navigation](../tutorials/navigation.md) |
| [Decorations](renderer-decorations.md) | The configured decorations, and their styles. | [Decorations](../tutorials/decorations.md) |

## Conventions

- **MUST** is a rule of the contract: a renderer that breaks it is wrong.
  **MUST NOT** is its negation. **SHOULD** is a strong default: break it
  only for a reason that the renderer documents. **MAY** is a choice of
  the renderer.
- A name, not a style: PyroManiac gives meanings (`decoration`,
  `orientation`), and the renderer maps each to its own style. There are
  no `class` options.
- The renderer never raises on content: a failed expression, an unknown
  decoration, or an unknown icon renders a fallback.
- Authorization is Ash's, with the scope of the user, for every action
  interface. No exceptions ([Authorization](#authorization)).
- The state that a user can share (the filter, the sort, the page of a
  list) is in the URL (`PyroManiac.ListState`).
- The examples use the Brewery domain of the tests.

## Authorization

Every action interface is authorized with the scope of the user. No
exceptions: a read, an action, a bulk action, an inline edit, a count, a
combobox option, a chip label, a lane, a related list, and a preset all run
through Ash with the scope.

- The renderer MUST pass the scope (the actor, the tenant, and the context)
  to each read and action: the forms, the bulk actions
  (`PyroManiac.Bulk`), `PyroManiac.KanBan.Info.lanes/2`, `PyroManiac.FilterChips`, and
  its own calls to Ash.
- The renderer MUST NOT pass `authorize?: false`, and MUST NOT read with
  another actor than the user's.
- A server renderer MUST decide what it shows with `Ash.can?/3` and these
  options by default:

  ```elixir
  Ash.can?({record_or_resource, action}, scope, maybe_is: true, run_queries?: false)
  ```

  - **Reads are by the page.** A navigation item, a palette command, and a
    link to a page show when the user can open the page:
    `PyroManiac.Navigation.Authorization.authorized?(page, scope)`, the
    check above on the read that the page names (`authorize_with/0`,
    `PyroManiac.Navigation.Page`).
  - **Writes are by the resource and the action.** An action button, a bulk
    action, an inline edit, a transition, and a lane control show when the
    check above passes for their action, with the record when there is one.

  The answer is the strict check of the policies alone: no query of the
  database, and no runtime check. An answer that the strict check cannot
  give (`:maybe`) is `true`: the renderer shows the control, and Ash
  authorizes the action when it runs. Pass the record when there is one, so
  that the expression checks run on its loaded fields. Other options are a
  setting of the app that the renderer documents, never a silent choice of
  the renderer.
- A client renderer (for example `PyroManiac.Solid`) MUST run each read and
  action through the tooling of AshTypescript (its RPC actions and typed
  queries), which authorize with the actor of the connection. It MUST NOT
  copy the policies into the client: the answers of what it shows come from
  the server, with the defaults above.
- A hidden control is a convenience, not security. Ash refuses an action
  that the policies forbid, and the renderer shows the error of Ash.

The precision of `Ash.can?` with these options is a property of the
policies of the app. Policies that decide with simple checks of the actor
give exact answers; filter checks and runtime checks give `true`. Refer to
[Policies](../tutorials/policies.md).

## The resource

The `pyro_maniac` section of a resource (`PyroManiac.Resource`) gives the
renderer three things. For the surface, refer to
[The surface](../tutorials/surface.md).

| DSL | For the renderer | Function |
|---|---|---|
| `default_label` | The name of a record: the title of a card, the text of a link, a combobox option, a chip, a badge. | `PyroManiac.Resource.Info.record_label/3`, `PyroManiac.Info.display_name/3` |
| `expose :action` (`loads`, `filter`, `sort`) | The surface: the actions and the fields that a UI can use. The renderer restricts what the user selects. | `PyroManiac.Resource.Info.exposed/2`, `public_fields/2`, `PyroManiac.Surface` |
| `realtime` (`mode`, `module`, `prefix`, `record_topics?`, `except`, `bulk`) | The notifications for the realtime updates of a UI. | `PyroManiac.Resource.Info.realtime?/1`, `realtime_bulk/1`, `PyroManiac.Realtime.topic/2`, `bulk_topic/1` |

<!-- tabs-open -->

### DSL

```elixir
defmodule Brewery.Batch do
  use Ash.Resource,
    domain: Brewery.Domain,
    data_layer: AshPostgres.DataLayer,
    extensions: [PyroManiac.Resource, PyroManiac.KanBan]

  pyro_maniac do
    default_label :batch_number

    realtime do
      mode :auto
      module BreweryWeb.Endpoint
      prefix "batch"
      record_topics? true
      except [:move_card]
      bulk [:advance_status]
    end

    expose [:read, :list, :kanban_read] do
      loads [:*, :recipe, :brewer]
      filter [:*, :recipe, :brewer]
      sort [:*, :recipe, :brewer]
    end

    expose [:destroy, :create, :update, :start_brewing, :advance_status, :complete, :move_card]
  end
end
```

### Renderer

```elixir
# the label of a record
PyroManiac.Resource.Info.record_label(Brewery.Batch, batch, scope)
#=> "B-2026-043"

# the sort that a user selected, restricted to the surface
PyroManiac.Surface.restrict_sort_input(Brewery.Batch, :read, "-recipe.name,secret")
#=> "-recipe.name"

# the realtime of a list
PyroManiac.SubscriptionManager.subscribe(Brewery.Batch)
PyroManiac.SubscriptionManager.handle_notification(message, %{on_update: :replace})
```

<!-- tabs-close -->

## Accessibility

Each guide has the rules of its components. These hold everywhere:

- **Keyboard.** Every control is reachable and usable with the keyboard,
  in reading order. A drag has a keyboard alternative. A dialog keeps the
  focus inside, Escape closes it, and the focus returns where it was.
- **Names.** Each control and each record has an accessible name (a
  record: its label, `PyroManiac.Resource.Info.record_label/3`). An icon
  button has a text name.
- **Not by color only.** A meaning of a decoration or of a position (a
  lane, a day, a bar) is also text.
- **Changes.** A polite live region announces a result that the user
  caused (a count, a save, an error), not each key press. A loading view
  has `aria-busy="true"`.
- **Errors.** An error is next to its input, linked to it
  (`aria-describedby`), and in text. An unexpected error shows a generic
  message, never its internals.
- **Motion.** An animation follows a change that happened (a move, a
  drop); it never plays for a change that did not move anything. With
  `prefers-reduced-motion`, nothing slides or moves; a cue that does not
  move (a flash, a color) stays.
- **Stability.** The activity of other users (realtime, presence) MUST NOT
  move what a user looks at or points at, until a change lands: a marker
  of presence does not change the size of what it marks.

## Checklist

- [ ] Each read and action with the scope of the user, never
  `authorize?: false`; what the renderer shows by `Ash.can?/3` with
  `maybe_is: true, run_queries?: false` (server), or through AshTypescript
  (client). [Authorization](#authorization)
- [ ] The state of each list in one encoding (`PyroManiac.ListState`): the
  filter and the sort restricted to the surface, the chips
  (`PyroManiac.FilterChips`), and the presets (`PyroManiac.FilterPresets`).
- [ ] The bulk actions with `PyroManiac.Bulk` (server) or
  `PyroManiac.Bulk.Rpc` (client).
- [ ] The kanban lanes of `PyroManiac.KanBan.Info.lanes/2`: static and
  dynamic, the "No lane" lane, the lane decorations, and for each lane
  action (`lane_action/2`) the add, edit, delete, and move of the lanes
  (with the keyboard alternative).
- [ ] The navigation, filtered for the user, and the command palette.
  [Navigation](renderer-navigation.md)
- [ ] A style for each configured decoration, and a fallback for an
  unknown one. [Decorations](renderer-decorations.md)
