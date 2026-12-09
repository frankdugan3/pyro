# Roadmap

Work deferred until `plans/pyro.md` is done. Nothing here is scheduled:
the order is decided when that plan is finished, and an item moves into
the plan (with its questions) when its turn comes.

**Contents:** 1. LiveView · 2. Pyro · 3. Design · 4. Components and
charts · 5. pyro_maniac · 6. Localization · 7. Release · 8. Upstream
and maintenance

## 1. LiveView

pyro_maniac's directives are lowered for Solid only. LiveView is the
largest deferred block, and most other LiveView items wait on it.

### 1.1 The LiveView lowering of pyro_maniac

- **What it replaces.** pyro_maniac_live_view (16k lines, 72 tests, its
  own params and bulk, not `ListState`) goes with the old view DSL. Its
  loosely coupled pieces may be reused: the toaster, the realtime bus, the
  presence identity and the attachment manager.
- **What it is.** The LiveView lowering of each directive: server reads,
  `assign_async`, streams, PubSub for `:realtime` and `:presence`,
  AshPhoenix forms for `:form` and `:run`.
- **What it needs first:** the LiveView setup channel of Pyro's template
  extension API (mount, assigns, events and subscriptions). A template
  with a read is a LiveView or a LiveComponent, not a function component.
- **No generated files** (decided). Each component module generates its
  LiveView code while it compiles (a `@before_compile` that lowers the
  template and returns quoted code, as `~H` does), so nothing on disk can
  go stale.
  - A template error is a compile error of that module, at the template's
    line.
  - Generated code is parsed with the template's file and line, so a Pyro
    bug is reported at the template too ("Pyro generated invalid code for
    this template; please report it", with the code).
  - A caller depends on the components it uses at compile time
    (`require`), so a changed child recompiles its callers.

### 1.2 LiveView gaps in Pyro

- **`:keys` outside a component:** a template outside a component has no
  colocated hook to bind keys in.
- **pyro_maniac's built-in commands** (the command palette, the
  navigation's shortcuts, `:palette`) are Solid-only.
- **The ash_localize integration** (`PyroManiac.Localize`): Solid has it.
- **`server?: true` state** (a LiveComponent). Decided; no component
  needs it yet.

## 2. Pyro

- **Rich text as a design concept.** `:concept={rich_text()}` is Pyro's
  own concept with fixed rules (block spacing, list indent, links, code,
  quotes, headings from tokens). Make it a concept of the design (the DTCG
  design and Studio's design editor) so a design sets these values and
  Studio shows them. It needs a concept shape without variants, intents
  or sizes.
- **SVG in the template language.**
  - camelCase tags (`linearGradient`, `clipPath`) and attributes
    (`preserveAspectRatio`, `gradientUnits`); only `viewBox` is allowed
    today.
  - Numbers printed the same on both targets: a fixed-precision number
    type (Elixir prints `2.0`, JavaScript `2`).
  - The charts do without both so far; gradients and clip paths would
    need them.
- **Expr built-ins by need:** `list_remove_tree`.
- **Decimals in Solid.** Solid compares decimals as numbers (exact to
  about 15 significant digits). A decimal-string helper comes when an app
  needs money-scale values.
- **Translatable interpolated labels.** `"Actions for " <> b.batch_number`
  and `"Comments on " <> …` are not one message, so a translator cannot
  reorder them. A message with a placeholder (`msg("Actions for
  %{name}", name: b.batch_number)`) that both targets lower to one
  `msgid`.
- **Plural messages.** pyro_maniac_solid's runtime messages
  (`assets/src/messages.json`) map one msgid to one string, so the import
  toast says "1 records imported" (also `importRows`, `importSkipped`).
  Plural forms (Gettext's `ngettext` in the catalogs that the locale plug
  serves, and `Intl.PluralRules` in the runtime) for the runtime and the
  templates' texts.
- **What stays hand-written** (no directive planned): Toaster's pausable
  timer, FileInput's drop filtering, the Calendar's now-line,
  KanbanBoard's inline rename.

## 3. Design

- **Missing parts of the design, by need** (no component needs them yet):
  - typography: font families, letter spacing, a text concept;
  - shadows beyond `floating`;
  - concepts `surface`, `row`, `cell`, `selection`, `overlay`,
    `focus_ring`, `link`;
  - a `current` state for `aria-current`;
  - a `spacious` density; row and cell sizes.
- **A visual review in Studio** of every component under every tint and
  concept, light and dark, both contrasts.
  - Brewery's amber: its `design.json` sets `primary` from the seed
    `{l: 0.62, c: 0.16, h: 65}` (the example of the Extend docs), not its
    old `--color-accent`; check the shade in the same pass.

## 4. Components and charts

### 4.1 Components

- **A Tooltip component** that wraps any control. IconButton's `tip` is
  its own today; a shared Tooltip (hover and focus, `popover="manual"`,
  Escape closes, the tip as the control's description) would serve
  Buttons, links and inputs too.
- **A per-component override of a record's label** (today the resource's
  `default_label`), when a page needs one.

### 4.2 More charts

The set today: BarChart, StackedBarChart, LineChart, AreaChart,
DonutChart, Sparkline, PivotTable. Each new chart follows their rules:
accessible as a table or "Show data", the shared tip controller
(`chart.ts`), the `chart_1` … `chart_8` palette with dashes and markers,
parts that link to the filtered list, and a pyro_maniac `:read` with `by`,
`series` and `measure`.

| Chart | Shows | Notes |
| --- | --- | --- |
| ScatterChart / BubbleChart | two measures per record (and a third as size) | needs a numeric x axis; points as links |
| ComboChart (dual axis) | bars and a line with their own axes (volume and pH) | two value axes, labelled by color and side |
| Histogram | the distribution of one measure | bins from the data or `bins={10}` |
| Heatmap / CalendarHeatmap | a value per cell of two groups, or per day | sequential palette (a new design role) |
| GaugeChart / BulletChart | one value against a target and ranges | Metric's `warning_at` / `danger_at` as ranges |
| FunnelChart | counts through ordered stages (a workflow) | stages from a workflow's states |
| WaterfallChart | a running total of changes | signed bars, the total at the end |
| BoxPlot | the spread of a measure per group | quartiles computed on the server |
| Treemap | shares of a hierarchy | a relationship tree, like TreeView's |
| RadarChart | several measures per group | only when a page needs it |

## 5. pyro_maniac

Every feature runs every read and action with the scope of the user, no
exceptions.

### 5.1 Kanban and ordering on more data layers

`PyroManiac.KanBan` and `PyroManiac.Ordering` rank with a fractional index
(a `:string` rank) and move with one atomic update. Only AshPostgres is
supported: the `pyro_fractional_key_between` PL/pgSQL function
(`PyroManiac.KanBan.PostgresExtension`), `MoveCard` in one statement, and
an index on the lane and the rank (`COLLATE "C"`).

| Data layer | Status | Work |
| --- | --- | --- |
| ETS | partial | the rank runs in Elixir (`FractionalKeyBetween`); `MoveCard` and the index are Postgres-only: a move in Elixir (read the neighbours, compute, update), no index |
| Mnesia | planned | as ETS, with the move in a Mnesia transaction |
| AshSQLite | planned | the rank as a SQLite expression (or in Elixir), the move in one statement or a transaction, an index with `BINARY` collation |
| AshCSV | planned | the rank in Elixir, the move as a read and an update of the file (no concurrent writers), no index |

For each layer:
- `FractionalKeyBetween` for the layer;
- `MoveCard` without a lost update (one statement, else a transaction,
  else documented limits);
- the setup transformer's index where the layer has indexes;
- the KanBan tests on the layer.

Dynamic lanes and `PyroManiac.KanBan.Lanes` follow the same table.
Ordering also wants other algorithms than `:fractional_index`: integer
positions with renumbering, for small lists read by position.

### 5.2 Lists and tables

- **Column layout per user on the server.** A DataTable's column order
  and hidden columns are kept in the browser today (under the page's
  module and the `:as` name). Store them in `PyroManiac.Preferences`
  instead, so they follow the user to other browsers, with the browser's
  copy as the fallback.
- **A map** from a location field.

### 5.3 Search

- **Cross-resource search in the command palette.** Each resource
  declares its search fields; Postgres `tsvector` where available, else
  `ilike`. A result opens the record's view.

### 5.4 Dashboards edited at run time

Users arrange what a dashboard's template offers; they never write
markup.

- A `Dashboard` component whose children are tiles, which users reorder,
  resize, hide and configure (filters, period).
- The layout is stored per user (shareable) in a resource that
  pyro_maniac's extension sets up, as `PyroManiac.FilterPresets` stores
  saved filters, and shared through Ash policies.
- A stored layout that a code change breaks falls back to the code's,
  with a message.
- Every read, action and policy stays checked at compile time.

### 5.5 History and undo

- A history behaviour that the app names: the versions of a record
  (values, actor, time, action).
- Integrations for AshPaperTrail, Ash temporal actions and AshEvents.
- Restore a version through an Ash action.
- A history view: a timeline and a diff.

### 5.6 Navigation

Count badges on navigation items are built (`count Batch do filter
expr(late?) end`). Still to come:
- **Breadcrumbs** from the navigation tree and the chain of open records
  (an option turns them off).
- **A tenant switcher:** the tenant resource, its read action and label
  field; the renderer sets the Ash tenant of the scope.

### 5.7 Forms

- **Row errors while typing.** A form with `:inputs` rows (New
  shipment's lines) shows a row's errors only after submit. Check the
  rows while the user types, as the action will run them (for example
  AshPhoenix's `validate` with `errors(for_path: :all)` in a generated
  action, called debounced), and put the errors on the rows.
- **Edit conflicts.** When AshTypescript runs updates with the original
  record and maps `StaleRecord`, the `conflicts version:` check switches
  to `optimistic_lock` underneath without changing the DSL. Asking
  upstream is Frank's call.

### 5.8 Presence

- **Record pages for ingredients and their categories.** Nobody can be
  "on" an ingredient or a category today: they have no `:get` page. When
  those pages exist (`IngredientPage` at `/ingredients/:id`,
  `IngredientCategoryPage`), add `:presence` on the `:get` and the stacks
  in the table and in the tree's `content` slot.
- **Presence per tab** ("Ana on Board"): the URL's view in the user's
  meta, if a tab needs it.

## 6. Localization

A component says *what* is localized; each target decides *how*.

- **`zoned` without a `time_zone` prop:** the hook falls back to the
  browser's zone, while the server's first render uses the page's zone.
  DatetimeInput always passes the prop; make the others consistent.
- **Locale data for `dist/live`:** `localize` needs its locale files
  (`mix localize.download_locales de` before `dist/live`'s tests; Studio
  sets `allow_runtime_locale_download: true`). Apps need a documented way
  to ship them.
- **Units over RPC.** `PyroManiac.Solid.Rpc.run_action/3` sends a unit as
  its number in the base unit (a decimal string), and Brewery maps the
  unit types for the codegen by hand. Ask upstream for a hook (an output
  callback in AshTypescript, or ash_localize dumping a unit as its
  number) and drop the wrapper then.
- **Declare ash_localize** as a dependency of pyro_maniac and
  pyro_maniac_solid once it is on Hex. Until then its types are found by
  module name and constraints, and `translate_error/2` is called when the
  module is loaded.

## 7. Release

### 7.1 Packages

- **npm.** `dist/solid` is `@pyro/solid` (0.1.0-dev, ships `.ts`
  sources); the CSS is in `dist/css`; pyro_maniac_solid and Brewery reach
  Pyro's `recover.ts` through an `@pyro/recover` path alias.
- **Before a publish,** someone checks that the `@pyro` npm scope is
  free (a manual step: it means asking the registry).

### 7.2 Decided for now, revisited at release

- **CSS ships only in the Hex package.** `dist/live` gets
  `components.css`, `tokens.css` and `icons.css` in `priv/static` (today
  its `priv/` has no CSS), which a LiveView app serves with `Plug.Static`:

  ```elixir
  plug Plug.Static,
    at: "/pyro",
    from: {:pyro_components_live, "priv/static"},
    only: ~w(components.css tokens.css icons.css)
  ```

  npm apps copy or alias the files, as Brewery does (`@pyro/css` to
  `dist/css`). An app with its own design file uses `components.css` and
  its own `tokens.css` and `icons.css`.
- **`@pyro/solid` ships TypeScript sources** (`"exports": {".":
  "./src/index.ts", ...}`); its README says that an app needs a
  TypeScript-aware bundler with Solid's JSX transform (Vite with
  `vite-plugin-solid`).
- **One version for everything.** The npm packages carry the `pyro` Hex
  version. One CI job on a `v*` tag runs the tests and `mix test.pixels`,
  then publishes the Hex and npm packages. `recover.ts`
  (`pyro/priv/ts/recover.ts`) becomes `@pyro/recover`, replacing the
  alias, and its header (which still names `@pyro/elements/recover.js`)
  is corrected.
