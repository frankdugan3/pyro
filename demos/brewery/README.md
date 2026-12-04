# Brewery

A demo of PyroManiac with its Solid client (PyroManiac.Solid): a brewery
with recipes, batches, a cellar board, quality tests, stock, customers, and
shipments. The UI is a Solid 2 single-page app; the data comes from
AshTypescript RPC. The view pages (and their generated specs) are gone:
pages become `~PYRO` app components (`plans/pyro.md` of the workspace).
Until then the app has the shell and the dashboard.

Stack: Phoenix, Ash, AshPostgres, AshAuthentication (password),
AshTypescript, AshStorage (disk), AshWorkflow (with AshOban and Oban),
AshStateMachine, PyroManiac, and PyroManiac.Solid. There is no Tailwind and
no esbuild. Vite builds the app.

## Setup

PostgreSQL must run locally (`postgres`/`postgres`). The databases are
`pyro_brewery_dev` and `pyro_brewery_test`.

```sh
mix setup        # deps, npm install, the database, the seeds, the build
mix phx.server   # http://localhost:4100
```

`mix setup` runs the aliases `assets.setup` (`npm install` in `assets/`) and
`assets.build` (`mix ash_typescript.codegen` and `npm run build`). In dev,
the endpoint watcher runs `npm run watch`. After you change a resource, run
`mix ash_typescript.codegen` again.

### Users

The seeds make one user of each role. The password of each is `brewery-demo`.

| Email                  | Role    | Can change                                                                                   |
| ---------------------- | ------- | -------------------------------------------------------------------------------------------- |
| `admin@brewery.test`   | admin   | everything                                                                                   |
| `manager@brewery.test` | manager | everything of the brewery: also activate and retire a recipe, dump a batch, approve a shipment, the suppliers, the staff, the cellar stages |
| `brewer@brewery.test`  | brewer  | the recipes (not their status), the batches (not a dump), the cellar tasks, the ingredients, the tanks |
| `quality@brewery.test` | quality | the quality tests                                                                            |
| `sales@brewery.test`   | sales   | the customers and the shipments (not an approval)                                            |
| `viewer@brewery.test`  | viewer  | nothing: reads only                                                                          |

## Layout

- `lib/brewery/`: the domains (`Accounts`, `Production`) and their resources.
- `lib/brewery_web/navigation.ex`: the navigation and the command palette.
- `design.json`: Brewery's design. It extends the library's
  (`pyro_components/design.json`) with Brewery's icons (`beer`, `hop`,
  `tank`). `mix assets.design` (`mix pyro.design`) writes its tokens and
  icons to `assets/src/design/` (generated, do not edit): `css/tokens.css`
  and `css/icons.css` replace the library's, `icons.d.ts` adds the names to
  `IconName`, and `icons.exs` (imported by `config/config.exs`) gives them
  to the LiveView `Icon`.
- The shell (the Pyro `AppShell`) and the pages (`assets/src/pages/`)
  render the components of the provider, `usePyro().components`, so a
  component replaced there applies to them too. The theme, density, and
  contrast menu is Pyro's `Preferences`.
- `assets/src/styles/theme.css`: Brewery's own variables (type, spaces,
  radii), for the pages, the auth pages, and `base.css`. The colors are the
  design's tokens (`--pyro-color-*`), so they follow `data-pyro-theme`.
- The decorations are the default set of PyroManiac (`neutral`, `info`,
  `success`, `warning`, `danger`).
- `assets/src/styles/layers.css`: the order of the cascade layers. `base.css`
  is in the `base` layer, below the `pyro` layers, so its element rules do
  not override the Pyro components.
- `assets/src/App.tsx`: the shell, the router, and the provider of
  PyroManiac.Solid.
- `assets/src/generated/`: generated (`mix ash_typescript.codegen`). Do not
  edit.

## Tests

```sh
MIX_ENV=test mix test           # the server: the channel, the session, the navigation editor
(cd assets && npx vitest run)   # the shell
(cd assets && npm run typecheck)
```

The browser tests of the view pages are gone with the pages. `mise.toml`
keeps the tasks of Playwright (`test:browsers`, `test:browser-db`,
`test:browser-assets`) for the tests of the new pages;
`BreweryWeb.Hooks.AllowEctoSandbox` and `:user_agent` in the `connect_info`
of the sockets let a browser share the SQL sandbox of a test.

## Notes

- Vite builds with `base: '/assets/'` and `cssCodeSplit: false`: there is
  no Vite HTML entry, so nothing would link split CSS.
- The page shell (`page_html/app.html.heex`) writes the current user as
  JSON in a `<script>` with `<%= %>`, because HEEx does not interpolate
  `{}` inside a `<script>`.
- Both root layouts inline `preferences-boot.js` of the Pyro components
  (`dist/npm`) in `<head>` (`BreweryWeb.Layouts.preferences_boot/1`, read
  at compile time), so the stored theme applies before the page renders.
  It is inlined, not a file of `priv/static/assets`, because Vite empties
  that directory on each build.
- The RPC routes are `POST /rpc/run` and `/rpc/validate`
  (AshTypescript). `/pyro_maniac/storage` forwards to
  `PyroManiac.Storage.Plug` (the uploads), and `/pyro_maniac` to
  `PyroManiac.Solid.Plug` (the companion).
- Sign-in uses the password strategy only. Sign out is a full navigation,
  because `/sign-out` is a server route.
- Oban and AshOban are configured by hand in `config/config.exs`; Oban
  runs the automatic steps of the workflows.
