# Pyro: the plan

Dec 4, 2026 · the one plan for the workspace

This plan holds only open work and open questions. Work deferred until
after it is in `plans/roadmap.md`.

## 1. Rules

- **Opinionated by design.** One way to do each thing. Defaults are
  strict and fail at compile time, with a fix. pyro_maniac sets the
  priorities.
- **One IR.** Every output comes from `%Pyro.IR.Component{}`; no emitter
  reads Spark state. The IR is a public API, versioned with semver.
- **Two native targets.** LiveView (`dist/live`) and Solid
  (`dist/solid`) render light DOM styled by `dist/css`. A feature that a
  target cannot lower is a compile error with a fix.
- **Conformance in the DSL.** A component states what it must render and
  do (stories, checks, behaviors); Pyro generates the tests for every
  target. No hand-written story tests.
- **Idiomatic output.** The LiveView 1.2 and Solid 2.0 output is what a
  good developer of each would write by hand. The reference is
  `Pyro.Component.Dsl` and the exemplars in `pyro/test/support/exemplars/`.
- **Framework hygiene.** Solid: no `any`, no casts beyond `as const`, no
  Pyro runtime imports. LiveView: `dist/live` calls no `Pyro.*` module at
  run time except the generated ones.
- **No third-party JavaScript in Pyro.** Framework JavaScript is a peer,
  never bundled; building Pyro needs no Node toolchain (`Pyro.NPM`
  fetches pinned, signature-checked packages). Apps may use their own.
- **TypeScript everywhere**, checked by `tsc`.
- **Credo, and no `@spec` or Dialyzer,** in every package; Elixir's type
  checker and `--warnings-as-errors`.
- **Every read and action runs with the user's scope** (pyro_maniac).

## 2. The loop and the tests

No full-suite runs: generate, then run only the tests of what changed.

1. Exemplars for a new feature (`pyro/test/support/exemplars/`), with
   snapshots of both targets (`PYRO_SNAPSHOTS=update`, reviewed when they
   change), and a tagged error test for each new error code.
2. `mix pyro.gen` in `pyro_components` (writes `dist/`, runs `tsc`).
3. The relevant tests:
   - pyro: `mix test test/pyro/dsl test/pyro/emitter test/pyro/template
     test/pyro/exemplars_test.exs`;
   - pyro_solid: `mix test`;
   - `dist/live`: `mix test --warnings-as-errors`;
   - Studio: `mix test test/pyro_studio/conformance_test.exs
     test/pyro_studio/conformance_browser_test.exs
     test/pyro_studio/behaviors_test.exs --include browser`; `mix
     test.pixels` before a release (CI runs it on `v*` tags);
   - pyro_maniac_solid: `npm run typecheck` and `npx vitest run` in
     `assets`;
   - Brewery: `mise run test:browser-assets`, then `mise run
     test:browser` (pass a file after `--`). The test assets are in
     `priv/static/test_assets`, apart from the dev watcher's; a test build
     keeps the files of the last one (no `emptyOutDir`), and a missing file
     under a static directory is a 404, not the app's HTML.

## 3. DSL, emitters and tooling

- **Not built:** `server?: true` state (a LiveComponent; decided, no
  component needs it yet).
- `list_remove_tree` (an Expr built-in) is left out until a component
  needs it.

### 3.1 Localization

A component says *what* is localized (a message, a value and its
format, a date-time input and its zone); each target decides *how*. The
browser does what it does best (the user's zone, native inputs, `Intl`);
the server does what it does best (Gettext, rendering on the server for
LiveView and later Hologram).

**Left in the library:**
- `zoned` without a `time_zone` prop: the hook falls back to the
  browser's zone, while the server's first render uses the page's zone
  (DatetimeInput always passes the prop).
- Locale data for `dist/live`: `localize` needs its locale files
  (`mix localize.download_locales de` before `dist/live`'s tests);
  Studio sets `allow_runtime_locale_download: true`. Apps need a
  documented way to ship them.

#### pyro_maniac

- The LiveView lowering of the ash_localize integration
  (`PyroManiac.Localize`; Solid has it).
- **Units over RPC.** `PyroManiac.Solid.Rpc.run_action/3` sends a unit as
  its number in the base unit (a decimal string), and Brewery maps the
  unit types for the codegen by hand. Later: ask upstream for a hook (an
  output callback in AshTypescript, or ash_localize dumping a unit as its
  number) and drop the wrapper then.
- **ash_localize is not a declared dependency** of pyro_maniac and
  pyro_maniac_solid until it is on Hex (its types are found by module
  name and constraints, `translate_error/2` is called when the module is
  loaded). Declare it once it is on Hex.

### 3.2 Directives instead of controllers

What stays hand-written (no directive planned): Toaster's pausable
timer, FileInput's drop filtering, the Calendar now-line,
kanban_board's inline rename.

### 3.3 Keys and shortcuts

- **LiveView gaps:** `:keys` in a template outside a component (it has no
  colocated hook) and pyro_maniac's built-in commands are Solid-only.
- **Docs:** the generated docs list each component's widget keys (decided;
  the IR's `keys` and the manifest's `"keys"` hold them, the docs do not
  show them yet).
- **Decided, not built:** Button's `<kbd>` is `aria-hidden`;
  `aria-keyshortcuts` gives the keys.

## 4. Design

- **Brewery's amber:** Brewery's `design.json` sets `primary` from the
  seed `{l: 0.62, c: 0.16, h: 65}` (the example of the Extend docs), not
  its old `--color-accent`; check the shade.
- **Missing parts of the design, by need** (no component needs them
  yet): typography (font families, letter spacing, a text concept);
  shadows beyond `floating`; concepts `surface`, `row`, `cell`,
  `selection`, `overlay`, `focus_ring`, `link`; a `current` state for
  `aria-current`; a `spacious` density; row and cell sizes.
- **Found by HSM:** some tokens are missing, and there is no "editor-mode
  preference"; HSM to say which tokens and what the preference is.
- **A visual check** of every component under the tints and the
  concepts, in Studio.

## 5. Components

- **HSM** can drop its copy of Brewery's AppShell
  (`hsm/assets/src/ui/AppShell.tsx`, `theme.css`, `base.css`) for the
  contract's `AppShell`.
- **Stories:** a story `frame` cannot give a `role="listbox"` parent (add
  a `listbox` frame that Studio's two renderers draw as
  `<div role="listbox">`), and story slots cannot set handlers on nested
  components, so CommandItem has no stories of its own.
- **Later:** Solid compares decimals as numbers (exact to about 15
  significant digits); a decimal-string helper comes if an app needs
  money-scale values.

## 6. pyro_maniac

pyro_maniac is on Ash in `~PYRO` templates, lowered for Solid. What is
left, by area; the LiveView lowering of all of it is 6.9.

### 6.1 Ash in `~PYRO`

- **The LiveView setup channel** of Pyro's template extension API
  (mount, assigns, events and subscriptions; with the LiveView lowering,
  6.9).
- **Decided for LiveView: no generated files.** Each component module
  generates its LiveView code while it compiles (a `@before_compile` that
  lowers the template and returns quoted code, as `~H` does), so there is
  nothing on disk to go stale. A template error is a compile error of
  that module, at the template's line; generated code is parsed with the
  template's file and line, so a Pyro bug is reported at the template too
  ("Pyro generated invalid code for this template; please report it",
  with the code). A caller depends on the components it uses at compile
  time (`require`), so a changed child recompiles its callers.
- **App components may not use** helpers, a controller, `messages`,
  roving focus, modal or families: a compile error that points to a
  library component (decided; not found in the code).

### 6.2 Reads and lists

- **Pagination:** a per-page `href`, so each page is a link.
- **SortMenu:** a nils option on `direction` (DataTable has `nils`).
- **Facet counts on a field's values** ("Active (12)") in the filter
  editor: for a field with a known set of values (an enum, a boolean, a
  `belongs_to` with its options loaded), one aggregate call counts each
  value under the read's filter without that field's own condition;
  debounced, one call when a field opens. `:facets` counts only a
  FilterBar's searches.
- **SVG in the template language:** camelCase tags (`linearGradient`,
  `clipPath`) and attributes (`preserveAspectRatio`, `gradientUnits`;
  only `viewBox` is allowed), and numbers printed the same on both
  targets (a fixed-precision number type; Elixir prints `2.0`, JS `2`).
  The charts do without them so far.

```question
**The user's order of a DataTable's columns.** DataTable already had grips to move a column (one in each header, one on each line of the Columns panel; pointer and keyboard: Space or Enter picks up, the arrows move, Space drops, Escape cancels), and sent `column_move`, but nobody kept the order: pyro_maniac did not wire it. Built: DataTable has a `column_order` prop (ids; a column it does not list keeps its place, so a column added later shows where the template puts it), and `list_value :column_order`. The header, the cells, the group rows and the footer's summaries follow it, through a new Expr function `list_order(items, ids)`, which works on both targets. A table with `:as` (as for `:show`) now gets `columnOrder={table.order()}` and `onColumnMove={table.on().order}`, and the order is stored with the hidden columns, in the browser under the page's module and the `:as` name, so it survives a reload. Every `:as` DataTable now shows the grips. A header moves by its grip, not by a drag anywhere on the header, because the sort button fills the header. While the grip drags, the whole column (header, cells, group rows, footer) follows the pointer, lifted, and the columns it passes slide aside to open the drop place (DataTable's controller; with reduced motion they move without the slide). So that the slide cannot make the drop place flip back and forth, `Pyro.Reorder` now finds the drop place of a plain list (no groups, no nesting: a table's rows and columns, a List, the Columns panel) from the items' middles measured when the drag starts (without their translations, again after a scroll or a resize), with a few pixels of hysteresis at each middle; KanbanBoard and TreeView keep the hit test under the pointer, as they slide nothing during a drag. Alternatives: (b) store the order on the server per user (`PyroManiac.Preferences`), with the hidden columns, so it follows the user to other browsers; (c) make the whole header draggable. I recommend the built way, with (b) later for the hidden columns and the order together. Keep it?
--- answer
Keep it for now, add b to the roadmap
```

### 6.3 Actions and forms

- **Inline edits:** DataTable's editor has no commit or cancel event.
- **New rows:** DataTable's `new_row` slot holds a `:form` of a create
  (the slot exists; pyro_maniac and Brewery do not use it).
- **A field's input for every generated form,** set on the resource
  (`pyro_maniac do input :kind, :select end`); a template still picks its
  own (`<Select :field={:kind}>`).
- **Edit conflicts, later:** when AshTypescript runs updates with the
  original record and maps `StaleRecord`, the `conflicts version:` check
  switches to `optimistic_lock` underneath without changing the DSL
  (asking upstream is Frank's call).

````question
**Row actions in a menu: `:run` on a MenuItem.** Batches' six row buttons are now one icon trigger ("Actions for B-2026-040", the `more` icon) that opens a Menu. To make that work, MenuItem got a native `click` event (`event :click, native: true`), and pyro_maniac lowers `:run`, `:can`, `:confirm` and `:to` on a MenuItem as on a Button: the item runs on its `click`, is hidden when the actor may not run the action, and asks first when it has `:confirm`. The menu's own `select` still follows. Danger items get `danger` and sit after a `MenuSeparator`:

```html
<:row_actions :let={b}>
  <Menu label={"Actions for " <> b.batch_number} icon_only size={:sm}>
    <MenuItem value="advance" icon="arrow-right" :run={advance(b)} :confirm="Move it to the next stage?">Next stage</MenuItem>
    <MenuItem value="comments" icon="message" :to="BatchComments(id: {b.id})" :open="drawer">Comments</MenuItem>
    <MenuSeparator />
    <MenuItem value="delete" icon="trash" danger :run={destroy(b)} :confirm="Delete this batch?">Delete</MenuItem>
  </Menu>
</:row_actions>
```

Alternatives: (b) a non-native `select` event on the item (in LiveView it needs a DOM id on every item for its hook); (c) a `RowActions` component that takes a list of actions and builds the menu. I recommend the built way (a): no new component, and the same directives as on a Button. Note: `"Actions for " <> b.batch_number` is not translated as one string, as with "Comments on ". Keep it?
````

### 6.4 Records and layers

```question
**Presence on a page: `:presence={:page}`.** Until now a page showed who was on a *record* (an AvatarStack in a row, a card or an event, for a user with that record open), but not who else had the *page* open: the channel of each page (`pyro_maniac:page:<module>`) already tracked its users on a view topic, and the client ignored it. Built: `<AvatarStack :presence={:page} />` fills the stack with the other users who have the page's component open (any of its tabs: `/batches?view=board` and `/batches` are one page; with a modal over it they are still on it), labelled "Viewing: Ana, Ben", and renders nothing when nobody else is there. The user is on the page while it is open (`followPage` joins its channel with the presence). Who is on a page is shown only to an actor who may open it (the page's `authorize_with`, as the navigation asks). Brewery has it in the header of each list page: `<PageHeader title="Batches"><:meta><AvatarStack :presence={:page} /></:meta>...` (Batches, Cellar, Recipes, Shipments, Quality tests, Today, Dashboard, Reports, Ingredients, Ingredient categories); record pages keep `:presence={batch}` (who is on that record), which is what their header means. Alternatives: (b) a stack per tab (the URL's view in the user's meta, "Ana on Board"); (c) automatic: AppShell shows the current page's users without a directive. I recommend the built way (an explicit directive, like `:presence={record}`, placed where the page wants it); (b) later if a tab needs it. Keep it?
```

- **Default display** (decided): a `:field` column without a body, and a
  generated form, show a date-time as an absolute date and an
  attachments relationship as AttachmentBadges (not found in the code).

### 6.5 Boards and time

```question
**Presence on ingredients and their categories.** Every view that shows records now shows who is on a record (`<AvatarStack :presence={b} />` in a row, a card or an event): the batches' views, the cellar, recipes, shipments, quality tests, Today and the dashboard. Ingredients (`/ingredients`, a DataTable) and ingredient categories (`/ingredient-categories`, a TreeView) have no record view: a user is "on" a record only on its `:get` page, so nobody can be on an ingredient or a category, and an AvatarStack there would never show. (a) Leave them without presence; (b) add record pages (`IngredientPage` at `/ingredients/:id`, `IngredientCategoryPage`), with `:presence` on the `:get`, and the stacks in the table and in the tree's `content` slot (`<:content :let={c}>{c.name} <AvatarStack :presence={c} /></:content>`); (c) count an open edit form (`:run={update(c)} :open="modal"`) as being on the record, which needs `:presence` on a form. I recommend (a) until those pages exist; (b) is the way when they do.
```

- **Calendar:** event moves. **Gantt:** resize (a whole bar's `move`
  exists).

### 6.6 Pages, navigation and the shell

- **AppShell:** a collapsed state.
- **Later:** a per-component override of a record's label (today the
  resource's `default_label`), when a page needs one.

````question
**The account menu holds the preferences, as a dialog, not a menu.** Brewery's header had a "Preferences" button (a popover of selects) and a separate "Account: Alex Admin" Menu (`role="menu"`: "Role: Admin", Sign out). A `role="menu"` may only hold menu items, so the theme and language controls could not move into it. Built: a new library component `AccountMenu` (both targets, Studio stories and behaviors): a button with the user's avatar and name (accessible name "Account: Alex Admin", a message, German "Konto: …"; on a phone only the avatar) that opens a native popover with `role="dialog"` and the same name. The panel shows the user (avatar, the name as a heading, a `detail` slot for the role), then its default slot, then an `actions` slot (Sign out). Tab moves through it, Escape and a press outside close it and give the focus back to the button. Preferences got `inline` (the choices in place, a `role="group"` named "Preferences", no button and no popover), and its theme, density and contrast are now rows of icon buttons: each row a native radio group (`role="radiogroup"` named by its label, "Theme"), each radio named after its value ("Dark") with a tip on hover and focus, the chosen one raised, the arrow keys moving and choosing (the browser's radios, both targets). Icons: sun / moon / monitor; the new `rows-2` / `rows-3` for comfortable / compact; the new `circle-half` / `contrast` for standard / more contrast (System is the monitor). A value without an icon (an app's own theme) shows its name. Language and Time zone stay selects, whose default now says "System" (was "Browser"). Brewery:

```html
<AccountMenu :if={actor != nil} name={if(actor.name != nil, do: actor.name, else: actor.email)}>
  <:detail>Role: {text(actor.role)}</:detail>
  <Preferences inline shortcuts />
  <:actions>
    <LinkButton icon="log-out" variant={:ghost} size={:sm} :to="/sign-out">Sign out</LinkButton>
  </:actions>
</AccountMenu>
<Preferences :else shortcuts />
```

Saving is unchanged (`pyro-preference` to `PyroManiac.Preferences`, `localStorage` as the fallback); the rows now also follow a change made elsewhere (the saved values that the provider applies after the first render, another tab), by watching `<html>`'s attributes. A signed-out page keeps a Preferences button of its own. To compare the two targets, Pyro's conformance tree now treats a radio's `name` as a reference, as it does ids (`pyro/priv/conformance/checks.js`), since each instance names its radios after its id. Alternatives: (b) keep a `role="menu"` for the actions and open a separate Preferences dialog from a menu item ("Preferences…"), one more click to change the theme; (c) a modal settings dialog. I recommend the built way (a disclosure dialog in place of the menu): the theme is one click away and the structure is honest for screen readers. Keep it?
````

```question
**A header button for the command palette: `:palette`.** Brewery's header now has an icon button after the notifications that opens the navigation's command palette, or closes it, as Ctrl+K (⌘K) does: `<IconButton icon="command" label="Command palette" size={:sm} tip :palette={BreweryWeb.Navigation} />`. The new pyro_maniac directive `:palette` takes a navigation module (a compile error when it is not one, when its palette is disabled, or when the component has no `click` event); the Solid lowering renders the button only while that navigation's palette is on the page, sets its `click` to toggle it, and fills `shortcut` with the hotkey as the platform writes it ("Ctrl K", "⌘ K"), so the tip reads "Command palette Ctrl K". The runtime keeps one palette per navigation (`NavigationPalette` registers its toggle in a module-level signal; no second palette). Solid only, like the palette itself. Alternatives: (b) a window event (`pyro-command-palette`) that any button may fire, without a directive and without the "only when there is a palette" check; (c) AppShell renders the button itself with `:navigation`, in a fixed place. I recommend the built way. Keep it?
```

### 6.7 Dashboards

````question
**Chart components.** Built in pyro_components, both targets, with Studio stories: BarChart (one bar per group), StackedBarChart (groups × series), LineChart (ordered groups, a line per series or per measure), AreaChart (stacked areas), DonutChart (shares, with a table of counts and percents), Sparkline (in a Metric's `chart` slot), PivotTable. The pivot-shaped ones take `row_headers`, `column_headers` and `cells` (`%{row:, column:, value:, href:}`), and `period` (`:day`, `:week`, `:month`) when the rows are dates. In a template:

```html
<LineChart label="pH by week" :read="ph <- QualityTest.read where kind == :ph"
  by={week(:tested_at, 16)} measure={[min(:value), avg(:value), max(:value)]} />
<StackedBarChart label="Volume by recipe and stage" :read="b <- Batch.read"
  by={:recipe} series={:stage} measure={sum(:volume)} :to="BatchesPage with f" />
```

Each chart is accessible as a table (BarChart, StackedBarChart, DonutChart) or has its data under "Show data" (LineChart, AreaChart), so every value is reachable by keyboard and screen reader. Keep this set and these props? I recommend yes; a ScatterChart or a dual axis can wait for a page that needs it.
````

````question
**Dashboard grid and tile.** `DashboardGrid` is a CSS grid of tiles, as many columns as fit: `size={:tile}` (the design's `width.tile`, now 10.5rem, for metrics; the line stretches to fill), `:panel` (22rem, charts) or `:wide` (30rem, tables); `framed` gives each child a tile's border. `DashboardTile` is a tile: a small `title`, an `actions` slot (View all) and `span={:one | :two | :row}`; the grid is a CSS container, so `:two` applies only once two panels fit (45rem). Example:

```html
<DashboardGrid>
  <DashboardTile title="Batches by brewer and stage" span={:two}>
    <PivotTable ... />
  </DashboardTile>
  <DashboardTile title="Late">
    <:actions><Link :to="BatchesPage with f.late? == true">View all</Link></:actions>
    <DataTable ... />
  </DashboardTile>
</DashboardGrid>
```

Keep these two components (a) as built, or (b) fold the tile into `Section` with a `span` prop? I recommend (a): a tile's heading is smaller than a section's, and `span` only means something inside the grid.
````

````question
**Metric: `icon` and an action badge.** Metric (both targets) has two new props: `icon` (a small icon next to the label, in a tinted square that turns warning or danger with the level) and `action` (a short call to action, such as "Review"). The action shows as a pill next to the value only when the value needs attention (the metric's level is warning or danger), so a calm tile stays calm. A tile with `:to` stays one link; the pill is inside it, not a second link, and the link has a visible focus ring. Trend and sparkline stay.

```html
<Metric label="Low stock" icon="package" action="Reorder"
  higher_is_better={false} warning_at={1.0} danger_at={5.0}
  :aggregate="low <- count of Ingredient.read where low_stock? == true"
  :to="IngredientsPage with f.low_stock? == true" />
```

Brewery: Dashboard (In production flask; Late clock + Review; Low stock package + Reorder; To approve check-circle + Approve), Today and Reports. Alternatives: (b) always show the action; (c) an `actions` slot with its own link (two links in one tile). I recommend the built way. Keep it?
````

````question
**Chart parts: tips and links.** Every chart now shows a tip on hover and keyboard focus (label, value, and the share on the donut, the total on a stack's row), from one shared controller (`chart.ts`) and one `popover="manual"` tip per chart. Parts link to the same filtered list as the legend: donut slices are real links in the tab order ("Fermenting: 4, 10%"), next to the legend's links; bar rows already were links. Stacked segments and line and area points are links for the mouse only (`tabindex="-1"`): the keyboard reaches the same values and links through the data table or "Show data", so there is no second, long tab path through every point. The donut's legend now wraps under the ring instead of being clipped. Keep it? I recommend yes; (b) would make every point focusable too.
````

```question
**IconButton: `extra_icon`, `shortcut` and `tip`.** The export buttons on Batches and Ingredients are icon buttons now: `download` plus a file-type icon (new icons `file-csv`, `file-spreadsheet`), named "Export CSV" / "Export Excel". IconButton got `extra_icon` (a second icon after the first; the button grows to hold both), `tip` (a styled tip under the button on hover and focus, instead of `title`) and `shortcut` (shown in the tip; `:shortcut="export_csv: E"` binds the key and sets it). "New batch" stays a labelled button. Keep these three props? I recommend yes; (b) a separate Tooltip component wrapping any control is the bigger, later step.
```

```question
**A lone tile on the last line of a dashboard grid now stretches.** `DashboardGrid` used to be a CSS grid (`repeat(auto-fill, minmax(22rem, 1fr))`), so a last line with fewer tiles left a gap, and a lone tile kept one column's width. It now wraps lines (flex): every tile grows to fill its line, so two tiles on a last line of three columns take half each, and a grid of one tile takes the whole width. A CSS grid cannot stretch only the last line; `grid-auto-flow: dense` only fills holes before a wide tile. Keep it? (a) yes, as built; (b) back to the CSS grid, and pages order their tiles so lines are full. I recommend (a): the dashboards then have no holes whatever the width.
```

```question
**The chart palette.** One categorical palette for every chart with several series (lines, stacks, areas, slices): the design roles `chart_1` … `chart_8`, the odd ones at their `accent` step and the even ones at `contrast_muted`, so neighbours differ in lightness as well as hue. A test (`pyro_components/test/pyro/components/chart_palette_test.exs`) resolves the tokens and checks each color ≥ 3:1 against the surface in light and dark (WCAG 2.2, 1.4.11), neighbours ≥ 1.5:1 apart, and any two apart in OKLab. Lines also differ by dash (solid, dashed, dotted, …) and marker (circle, square), so color is not the only cue; the legend shows both. Single-series charts (BarChart, Sparkline) stay in the primary color. Keep it? I recommend yes.
```

```question
**Where a line chart's value axis starts.** Today the axis starts at 0 when the smallest value is at most a quarter of the largest, else it fits the data (pH 4.0–4.6). A count over few weeks (2 and 3 batches) then fits to 2–3 with ticks 2, 2.25, 2.5 (Today shows 12 weeks, which include a 0, to avoid it). (a) Keep the rule; (b) pyro_maniac passes `zero={true}` for `count` and `sum` measures, so counts and volumes start at 0 and averages, lows and highs fit; (c) as (a), with whole-number ticks when every value is whole. I recommend (b).
```

```question
**The signed-out home page.** Dashboard is at `/` with `authorize_with(Batch)`; the router sends a signed-out visitor of any page, `/` too, to the sign-in page, and the menu of a signed-out user lists no pages. `test/brewery_web/pages_test.exs` now expects that (it used to expect an anonymous Dashboard). Keep the home page for signed-in users only? I recommend yes; a public landing page would be a separate route.
```

```question
**"Tests failed, 7 days" on Today.** New reads `QualityTest.this_week` (the last seven days) and `last_week` (the seven before), exposed with `aggregate? true`, give Today's metric and its trend, and Reports' "Average pH, 7 days". They are rolling seven days, not the calendar week. Keep rolling days? I recommend yes: a Monday morning would otherwise show an empty week.
```

```question
**Fonts of the browser screenshots.** With the pinned test fonts (`bin/test-fonts`, DejaVu only), Chromium resolves the app's `Inter, "Segoe UI", system-ui, …, sans-serif` at regular weight to DejaVu Serif, so Brewery's screenshots show serif body text (headings are sans). The page's CSS is right: every heading, PageHeader too, computes the sans stack. (a) Add a fontconfig rule to `bin/test-fonts` that sends unknown families to DejaVu Sans (Studio's pixel references then change once); (b) leave it. I recommend (a), with the pixel references updated in the same change.
```

### 6.8 Comments, activity and notifications

- **Comments:** "Ana is typing" (Comments has the `typing` prop), and
  attachments on comments.
- **Notifications:** the unread count on a navigation item.
- **Activity:** workflow transitions and attachments added, in the
  record's stream (`:activity` has its versions and comments).

### 6.9 The renderers

- **Solid:** the runtime's `Selection` type
  (`pyro_maniac_solid/assets/src/types.ts`) cannot express calculation
  arguments or a relationship's own query options, and needs to.
- **Solid:** the test page warns that `Pyro.Components.Live.Badge.badge/1`
  is undefined (it does not depend on `dist/live`).
- **LiveView** (set aside). pyro_maniac_live_view (16k lines, 72 tests;
  its own params and bulk, not `ListState`) goes with the view DSL; its
  loosely coupled pieces (toaster, realtime bus, presence identity,
  attachment manager) may be reused. What replaces it is the LiveView
  lowering of each directive (server reads, `assign_async`, streams,
  PubSub, AshPhoenix forms); it needs the LiveView setup channel of the
  extension API (6.1), since a template with a read is a LiveView or a
  LiveComponent, not a function component.

### 6.10 The move

- HSM is not part of this plan: it moves separately, later.
- **`mix pyro_maniac.gen.page Brewery.Production.Batch`** (not built):
  writes a page component (a DataTable with filters, a record view, the
  create and update forms) as the start of a new page.
- **Library work left** (besides 6.2–6.6): FileInput and ValueInput
  (`form_field`), CommandPalette (`loading`).
- **The navigation editor's Solid UI** waits on the question below.

```question
**The navigation editor's Solid UI.** The server side is there (`PyroManiac.Solid.NavigationEditor`: `GET /` gives the navigations' trees, `POST /move` rewrites the navigation's source with Igniter, dev only; Brewery mounts it at `/dev/navigation_editor`), but its Solid page went with the view DSL, and the plan does not say what replaces it. (a) A component of the runtime, `<NavigationEditor endpoint="/dev/navigation_editor" />` exported by pyro-maniac-solid, hand-written TSX on Pyro's TreeView (`reorder ... nest true`; a move posts to `/move` and reads the tree again), which an app mounts on a dev route; (b) an app component in Brewery's template language, which needs a new directive for the editor's endpoint (`:navigation_editor={BreweryWeb.Navigation}` on a TreeView); (c) drop the editor (edit `navigation.ex` by hand). I recommend (a): it is dev tooling, not an app page, and needs no new directive.
```

Decisions to review from layers and reads:

```question
**`:eager` on a Popover that keeps its own state.** A read inside a component closes with the component's `open` only when the template gives it (`<Popover label="Tests" open={show}>`); a Popover opened by its button (`popovertarget`, no `open`) has no state the page can see, so its reads run at once, and `:eager` changes nothing there. (a) Leave it: give `open` (and handle `close`) where reads should wait; (b) the lowering takes the state over: a Popover with a read inside and no `open` gets `open={openL4C9()}` and the handlers of its trigger, so its content waits for the first open. I recommend (a): (b) rewires the trigger and the browser's popover handling for a small saving.
```

```question
**Row expansions keep their open rows in the read.** `<DataTable :read="b <- ..."><:expansion :let={b}>...</:expansion></DataTable>` now gets the expand toggle: `createRead` keeps the open rows' ids (not in the URL, lost on a reload) and marks them `expanded`. Keep it? (Alternative: an `:as` list value of the open rows, kept in the URL as `?table[open]=id1,id2`.)
```

```question
**A `:let` with the name of a read.** RecipePage had `<DataTable :read="b <- {recipe}.batches ..."><:expansion :let={b}><ul :read="tests <- {b}.quality_tests ..."></ul></:expansion></DataTable>`: the slot's `b` has the name of the read `b`, so the lowering took `{b}` in the inner read for the read (which runs once) and put the inner read in the page's setup, where `b` does not exist; Brewery's `tsc` failed (`Cannot find name 'b'`). I renamed the read to `batches`. (a) Make it a compile error: a `:let` or a `:for` variable may not have the name of a read or a get of the template ("`b` names a read and the `:let` of `<:expansion>`: give each its own name"); (b) let the innermost name win (the lowering follows the scopes, so the inner read runs per row). I recommend (a): it is a small check beside the one that already refuses two reads of one name, and a template that reuses a name is hard to read anyway.
```

From import:

```question
**Where an import's upsert is declared.** Built: `expose :create, import?: true, import_upsert: :unique_name`, so the create action stays a plain create for forms, and the import passes `upsert?: true, upsert_identity: :unique_name, upsert_fields: {:replace, <the row's columns>}` to `Ash.bulk_create/4`. As with any Ash upsert, only the create action's policies run, also for the rows that update a record. (a) Keep the `expose` option; (b) import with a create action that is an upsert itself (`create :import do upsert? true; upsert_identity :unique_name end`, `expose :import, import?: true`), pyro_maniac adding only the `upsert_fields` of the row's columns; (c) as (a), and refuse a row that would update a record the actor may not update (a read and an `Ash.can?` of the update action per matched row). I recommend (a) now, (c) if a resource's create and update policies differ.
```

## 7. Brewery

- **Brewery uses and tests every feature of 6**, as a good app would use
  it, not as a fixture: record links and action forms use
  `:open="modal"`, comments in a drawer, columns that matter are shown
  and the rest optional, and every page has its shortcuts. Each feature
  has a page in Brewery and a browser test (`test/brewery_web/browser`).
- **Missing in Brewery:** new rows (a DataTable `new_row` with a create
  `:form`, 6.3) and Shipments' lines in an expanded row (only the Recipe
  page has a row expansion).
- **Upgrade `assent`** (0.2.13 in `mix.lock`, EEF-CVE-2026-117656,
  through ash_authentication 4.15.1) when a fixed release is out.

## 8. Release

- **npm.** `dist/solid` is `@pyro/solid` (0.1.0-dev, ships `.ts`
  sources); the CSS is in `dist/css`; pyro_maniac_solid and Brewery reach
  Pyro's `recover.ts` through an `@pyro/recover` path alias. Before a
  publish, someone checks that the `@pyro` npm scope is free (a manual
  step: it means asking the registry).

- **Decided for now; revisited when it is time to release:**
  - **CSS ships only in the Hex package.** `dist/live` gets
    `components.css`, `tokens.css` and `icons.css` in `priv/static`
    (today its `priv/` has no CSS), which a LiveView app serves with
    `Plug.Static`
    (`plug Plug.Static, at: "/pyro", from: {:pyro_components_live, "priv/static"}, only: ~w(components.css tokens.css icons.css)`);
    npm apps copy or alias the files, as Brewery does (`@pyro/css` to
    `dist/css`). An app with its own design file uses `components.css`
    and its own `tokens.css` and `icons.css`.
  - **`@pyro/solid` ships TypeScript sources** (`"exports": {".":
    "./src/index.ts", ...}`); its README says that an app needs a
    TypeScript-aware bundler with Solid's JSX transform (Vite with
    `vite-plugin-solid`).
  - **One version for everything:** the npm packages carry the `pyro`
    Hex version; one CI job on a `v*` tag runs the tests and
    `mix test.pixels`, then publishes the Hex and npm packages.
    `recover.ts` (`pyro/priv/ts/recover.ts`) becomes `@pyro/recover`,
    replacing the alias, and its header (which still names
    `@pyro/elements/recover.js`) is corrected.
- **Report upstream, or drop** (Frank's call; filing an issue is
  public): `igniter.install ash_workflow` crashes
  (rewrite 1.3.1, `CaseClauseError :hmac`); the AshTypescript installer
  writes two empty `post ""` routes with `--no-esbuild`; the
  AshAuthenticationPhoenix installer adds confirmation and magic-link
  routes before a User exists.
