# PyroManiac.Solid

The server side and the Solid 2 runtime of PyroManiac's Solid client.

- **The runtime.** The npm package `pyro-maniac-solid` (`assets/`): the
  Pyro component adapters, the RPC client (the functions that AshTypescript
  generates from the exposed surface, `PyroManiac.Domain.Typescript`), the
  companion client, the realtime channel, the list state, the filters, the
  boards, the layers, and the guard of the forms.
- **The companion.** `PyroManiac.Solid.Plug` answers what only the server
  knows, for the actor of the request, by resource (its module name):
  `Ash.can?/3`, the chips of a filter, the kanban lanes, the options of a
  filter on a relationship, the filter presets, the Markdown preview, and
  the navigation. `PyroManiac.Solid.Channel` pushes the realtime changes
  and the presence.

The view DSL and its spec runtime (`PyroManiac.Solid.Page`, `mix
pyro_maniac.solid.gen`, the generated specs) are gone: pages become `~PYRO`
app components (`plans/pyro.md` of the workspace).

## Setup

```elixir
config :pyro_maniac_solid,
  # The application of the resources (the companion and the channel).
  otp_app: :my_app,
  presence: MyAppWeb.Presence,
  identity: {MyAppWeb.PyroManiac, :identity}

# A sort on a relationship path (`recipe.name`) needs this formatter.
config :ash_typescript,
  input_field_formatter: {PyroManiac.Solid.InputFormatter, :parse}
```

The router forwards the uploads before the companion, both in a pipeline
with the session, the actor, and the CSRF protection:

```elixir
scope "/" do
  pipe_through :browser
  forward "/pyro_maniac/storage", PyroManiac.Storage.Plug, otp_app: :my_app

  forward "/pyro_maniac", PyroManiac.Solid.Plug,
    otp_app: :my_app,
    markdown_preview: {MyApp.Markdown, :preview}
end
```

The socket of the channel assigns the actor in `connect/3`
(`PyroManiac.Solid.Channel`). A page joins `pyro_maniac:page:<key>` with
the resources whose changes it gets (`joinPage(socket, key, { resources,
presence })`). The client sends `_csrf_token` from the `<meta
name="csrf-token">` of the page in the params of the socket, and as the
`x-csrf-token` header of each companion request.

## Names

- Filters and sorts send the **names of Ash** (`late?`, `brew_date` in the
  format of the input: `brewDate`), because AshTypescript reads them with
  the input formatter only (`PyroManiac.Solid.Client.request_field/1`).
- Records come back with the **client names** of the resource
  (`field_names`: `late?` is `isLate`; `PyroManiac.Solid.Client.field/2`).
- A read selects a load only when the `allowed_loads` (or `denied_loads`)
  of its RPC action permit it (`PyroManiac.Solid.Client.load_allowed?/2`).

## Errors

The companion and the upload endpoint send only what a user may see
(`PyroManiac.Solid.Companion.error_message/1`): the messages of an invalid
input, or "You cannot do this." for a forbidden action. Any other error is
logged on the server, and the client gets "The action failed."

## Bulk actions

A bulk action runs in one call over the RPC of AshTypescript: the action is
exposed with `bulk? true`, and `PyroManiac.Domain.Typescript` generates a
typed function for it (`bulkAdvanceBatches({ input: { readAction?,
selection, input }, fields })`, `PyroManiac.Bulk.Rpc`). The selection is
the ids of the selected records, or every record that a filter matches
("Select all matching": its `filter` and `extra`), read by `readAction` (an
exposed read; the primary read by default). The answer has the counts and
the error of each record that failed, and `rolledBack` when the run rolled
back as a whole (`transaction :all` and `rollback_on_error? true`). A
`confirm` expression is evaluated on every selected record (the
`...Confirm` function): each distinct message shows once, with its count.

## Boards

The change of a card on the channel has its position: `actionName`, `lane`,
`rank`, and for an update `previousLane`, so the board places the card
without a read of its lanes. The ranks are fractional keys that compare
with `COLLATE "C"` (`PyroManiac.KanBan.PostgresExtension`). The user who
picks up a card shows on it for the others, with its drop target (the
presence of the edit topic).

## The navigation editor (development)

`PyroManiac.Solid.NavigationEditor` reads the tree of each navigation
module and rewrites the `nav` section of the source for a move
(`PyroManiac.Navigation.Editor`, which needs Igniter as a dependency of
development); the code reloader compiles it. Its Solid UI went with the
spec runtime. Mount it in development only:

```elixir
scope "/dev" do
  pipe_through :rpc
  forward "/navigation_editor", PyroManiac.Solid.NavigationEditor, otp_app: :my_app
end
```

## Components

The runtime renders through the components of `PyroComponents`
(`assets/src/components.ts`). By default they are the Pyro components of
`pyro_components`, generated as native Solid components into `dist/solid`
(`@pyro/solid`, run `mix pyro.gen` in `pyro_components`), behind the
adapters of `assets/src/pyro/`. The application loads `dist/css/tokens.css`
and `dist/css/components.css`. To replace some:

```tsx
<PyroManiacProvider components={{ ...pyroComponents, Button: MyButton }} ...>
```

An application that imports `@pyro/solid` itself and links
`pyro-maniac-solid` (a `file:` dependency, or a workspace) has two copies of
`@pyro/solid` unless Vite dedupes it: two scopes, two registries, and a
component of the app that does not see the provider. Add it to `dedupe`
(with `solid-js`), as the Brewery demo does:

```ts
// vite.config.ts
export default defineConfig({
  resolve: { dedupe: ['solid-js', '@solidjs/web', '@solidjs/router', '@pyro/solid'] },
});
```

The provider is also the scope of the Pyro components: pass the user's
`locale` and `timeZone` (from `PyroManiac.Scope.pyro_scope/1` on the
server), and every string, date, number and size shows in them, with the
library's CLDR table; nothing is shown in the browser's own time zone.
Without them, the library's default locale and `Etc/UTC` apply.

```tsx
<PyroManiacProvider locale={user.scope.locale} timeZone={user.scope.time_zone} ...>
```

A test that renders a Pyro component outside the provider wraps it in
`<ScopeProvider locale="en" timeZone="Etc/UTC">` (`test/support/render.tsx`).

The `data-part` names of the Pyro components are public API (a rename is a
major version); restyle a part in the design, not with a class.

## Tests

```sh
mix test
mix credo --strict
cd assets && npm test && npx tsc --noEmit
```
