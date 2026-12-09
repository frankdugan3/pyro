# Pyro Studio

Pyro Studio is a dev-only Phoenix LiveView app. It previews the plain custom
elements of a Pyro component library, live, and hosts an MCP server for agents.

```sh
cd pyro_studio
mise exec -- mix phx.server     # http://127.0.0.1:4242, MCP at /mcp
```

Studio never loads the component library. It runs `mix pyro.gen --diagnostics json`
in the library's own process and reads only the generated output.

## Generated output

`config :pyro_studio, :dist_path` is the output root (default `../dist`).
Studio serves the whole root at `/dist`, with `cache-control: no-store`.

| Path | Used for |
| --- | --- |
| `css/tokens.css` | Linked by every preview page |
| `css/<tag>.css` | Shadow DOM sheet. The element embeds the same text; server-rendered shadow roots link the file |
| `css/components.css` | Light-DOM sheets of every component |
| `design/tokens.dtcg.json` | The `design_tokens` tool |
| `npm/index.js`, `npm/runtime.js`, `npm/<tag>.js`, `npm/controllers/` | The elements |
| `npm/stories.json` | Components, stories, cells and themes |
| `npm/custom-elements.json` | The `get_component` IR summary |

After a generator run, Studio reloads only the iframes of affected components.
`css/<tag>.css`, `npm/<tag>.js` and `npm/controllers/<tag>.js` affect `<tag>`.
`css/tokens.css`, `css/components.css`, `npm/runtime.js` and `npm/index.js` affect
all. Removed files count like written files.

## The UI

- The sidebar lists components with their compile status.
- The main pane shows each story's cells as iframes, the docs and diagnostics.
- Tabs on the component page switch between the preview and the code
  (`Pyro.Studio.Code`, `?tab=` and `?file=` in the URL):
  - **Source**: the component module, its controllers and the modules they
    import, transitively.
  - One tab per adapter with the files it generated for the component:
    Custom elements (`npm/src/<tag>.ts`, the CSS), LiveView (the live and SSR
    modules, the test) and Solid. An adapter without
    output for the component has no tab.

  The code is highlighted with Lumis (`Pyro.Studio.Highlight`): token classes
  in the page, and one stylesheet at `/highlight.css` that merges the
  `github_light` and `github_dark` themes into `light-dark()` colors, so it
  follows the color mode. Each language needs its `lumis_wasm_*` dependency
  in `mix.exs` (Elixir, HEEx, comment, TypeScript, TSX, JavaScript, CSS,
  HTML); a file in another language shows as plain text. Studio compiles the
  parsers in the background at boot.

  In a `~PYRO` template, hovering a directive or a template function
  (`:if`, `:pm-read`, `pm_text`) shows its doc, where it goes and the module
  that documents it (`Pyro.Studio.Directives`): Pyro's own directives and
  those of every template extension that the app has loaded. In an
  expression, the operators (`and`, `<>`, `||`), the forms (`if`, `msg`,
  `Enum.map`) and the built-in functions (`date_add`) show their one-line
  doc too (`Pyro.Template.expressions/0`); the CSS and the Elixir around
  the sigils do not.

  The sidebar keeps the open tab when you switch components. Click the path
  above the code to copy its absolute path. The previews stay mounted while a
  code tab is open, and a generator run refreshes the open file.
- The toolbar has the color mode (system, light, dark), the preview theme
  ("Story theme" or one theme for every preview) and the capture controls.

### Design

`/design` (the **Design** link in the sidebar) shows and edits the library's
design file (`Pyro.Design`): `design.json` in the library's project, or
`config :pyro_studio, :design_path`. The file is meant to be edited here, not
by hand.

Every value of the file has an input; there is no raw editing. The sidebar
has a tab for each section: **General** (extends, prefix, CSS functions, theme
attribute, default theme), **Ladder** (each step with its swatch in every role and theme,
each separation with the steps it covers, each tint with an example of its
fills under each role's text), **Roles** (each role edited in its own colors, which
follow the Studio color mode; OKLCH sliders for each seed, with the role's
swatches in every theme; a tint swatch has a gauge: the `over`
gray as the track, the `of` color filled to its opacity in the tint), **Themes** (with remaps and component properties), **Scales** (each scale
with its description and guide, each entry with its value, description and
guide),
**Modes** (values, scale multipliers, ladder overrides), **Intents**,
**Concepts** (properties, states, variants and their step references,
sizes), **Icons** (the path of each icon, with a preview), **Functions**
and **Motion** (the public motion tokens: a role, a duration and an
easing). Every documented value has its `description` (one line,
required for steps, separations, tints, scale entries and concept sizes)
and its `guide` as inputs, and a list item or a map entry shows its
description next to its name. Lists and maps add and remove entries; list items reorder by
drag and drop on their handle (⠿), or Alt+Up and Alt+Down on it. Renaming a
step, a role or a theme renames every reference to it. **Contrast**
lists every pair that the design must meet, lowest margin first; failing
pairs are red. **Source** shows the file as JSON, highlighted by Lumis, read
only.

A design that extends another (`"extends"`, `Pyro.Design.Extend`) shows the
effective design, the base merged with the file. Each value says where it
comes from: *inherited* (only the base has it) or *overrides the base*, with
**Reset** to inherit it again. Changing an inherited value writes only the
override into the file (an entry of a named list gets its `name` and the
changed key); removing an inherited key writes `null`. An inherited entry of
a named list cannot be renamed or removed, and such a list keeps the base's
order. `Pyro.Studio.Design.Inherit` does this.

`Pyro.Studio.Design.Schema` describes every key of the file, and
`Pyro.Studio.Web.DesignForm` renders the inputs from it. Each change edits
the draft (the decoded file, in its key order) and builds it at once with
`Pyro.Design.parse/2`, so the page shows what the generator would build
before anything is written. A draft that fails a design check shows the
messages and the failing pairs, and cannot be saved.
**Save** writes the file, if it did not change on disk meanwhile, and runs
the generator; **Revert** loads the file again.

### Plans

`/plans` (the **Plans** link in the sidebar) is a reader for the Markdown files
of the workspace's `plans/` directory (`config :pyro_studio, :plans_path`),
including subdirectories such as `plans/research/`. `Pyro.Studio.Plans`
renders them with MDEx: tables, task lists, alerts and footnotes; heading
anchors and a table of contents of the `##` and `###` headings; code blocks
highlighted by Lumis with the same `/highlight.css` as the code tabs. Links
to other `.md` files, and inline code that names an existing plan, open in the
reader. Raw HTML in a plan is escaped. With `watch: true` (dev), saving a plan
re-renders the open page.

The reader edits plans, block by block (`Pyro.Studio.Plans.Blocks`): click a
block, or its **Edit** button, to edit its Markdown, then **Save** (Ctrl+Enter)
or **Cancel** (Escape); saving a block empty deletes it. **Delete** removes a
block and **Delete plan** removes the file (after a confirmation). The bar at
the top undoes the last change. A save finds its block again by its text, so
a plan that an agent changed meanwhile is never overwritten: the save stops and
the page reloads. While a block is open, changes on disk wait until Save or
Cancel.

A table opens in a grid editor (`Pyro.Studio.Plans.Table`): an input per
header and body cell, an alignment per column (Default, Left, Center, Right:
`---`, `:---`, `:---:`, `---:`), and buttons that add a row or column after
another (or at the end) and remove one. Enter moves down a column (Shift+Enter
up), Ctrl+Enter saves and Escape cancels. Save writes the table as GFM with
padded columns and every `|` in a cell escaped as `\|`; inline Markdown in the
cells stays as written, and a table saved without changes keeps its text.
**Edit as text** switches to its Markdown, with the grid's changes in it.

**The agent.** The agent panel beside the plan sends it to the agent (see
Agent requests): **Process answers** works the answered questions into the
plan; **Implement** does the open work of the whole plan or of one `##`
section, with optional instructions; and a free question. The prompts are in
`Pyro.Studio.Plans.Prompts` and leave the rules to `CLAUDE.md`. The panel
shows what the agent says and the tools it runs, its permission requests
with their choices, *Cancel*, *Compact*, *Clear*, *Stop* and *Restart*;
each plan has its own conversation with the agent. The agent's edits to the
plan show as they land. *Agent* in the toolbar hides the panel.

**Questions.** A fenced block with the info string `question` is a question
for the reader. The answer goes after a `--- answer` line in the same block:

    ```question
    **Sort rows.** Data, or `sort_rule` children?
    --- answer
    Data.
    ```

The reader shows each question with an answer field and **Save answer**
(Alt+Enter) and **Cancel** buttons, and counts the answered ones at the top of
the plan; the plan list shows each plan's number of unanswered questions.
The contents beside the plan link every question, under the heading it
follows, by its leading bold title (or its first line), marked open or
answered.
Alt+N and Alt+P move to the next and previous question and focus its answer field (except in
the block editor). Agents write questions this way and read the answers from
the file.
`Pyro.Studio.Plans.Question` parses the blocks, and `attach/2` is an MDEx plugin
that renders them in a static document.

MDEx needs its Lumis build: `config :mdex_native, syntax_highlighter: :lumis`
(in `config/config.exs`).

The color mode (System, Light, Dark) is on the top bar of every page
(`Pyro.Studio.Web.UITheme`). It is stored in `localStorage` and applied by an
inline script before first paint. The CSS uses `color-scheme` and `light-dark()`. Previews keep their
own theme through `data-pyro-theme` on `<html>`.

Each preview is a bare page at `/preview/:component/:story/:cell` with no framework.
It loads `/studio/preview.js` (console errors) and `/studio/preview-client.js`.
The client imports `/dist/npm/runtime.js`, sets `PyroElement.styleTransform` to
the forced-state transform, and then imports `/dist/npm/index.js`. A cell prop
that has no attribute (a list of items, lanes or bars) cannot be in the markup:
the page carries those props as JSON in `#pyro-properties`, and the client sets
them as properties once the element is defined. When the page is ready, the
client sets `data-pyro-ready` on `<html>` (empty, or the error).

## Screenshots and snapshots

Studio does not launch or drive a browser. The Studio tab in your browser captures
itself with the Screen Capture API and uploads each image to the server.

1. Open Studio and click **Enable capture**. Share this tab when the browser asks.
   The header shows the status: off, on (with the crop method) or track ended.
2. An MCP tool call asks `Pyro.Studio.Capture` for a capture. It sends the request
   to the Studio tab, which renders the cell in the capture stage (bottom right),
   captures it and uploads the PNG to `POST /capture/:id` with a one-time token.
3. The tool replies with the image and its metadata.

The crop uses Element Capture (`RestrictionTarget` and `track.restrictTo`) where the
browser has it, else Region Capture (`CropTarget` and `track.cropTo`), else a canvas
crop of the full tab. Output is 1x (CSS pixels) unless the call asks for `native`.

Hover, active and focus states are forced without a pointer: the style transform
rewrites `:hover` to `:is(:hover, [data-pyro-force~="hover"])`, and the preview sets
`data-pyro-force` on the part or the host. Media emulation (reduced motion, forced
colors) is not possible natively; the tools return a note instead.

`snapshot` needs no capture permission. It needs only an open Studio tab.

## Accessibility audits

The `a11y_audit` tool runs axe-core on a story cell. Like `snapshot`, it needs
an open Studio tab but no capture permission.

1. The tool makes sure that axe-core is on disk. `Pyro.NPM` fetches the
   version of `config :pyro, :npm` (`"axe-core": "4.14.0"`) into
   `_build/npm/node_modules/axe-core`. It needs no Node. To fetch it before
   the first audit, run `mix pyro.npm.install`.
2. The Studio tab renders the cell in the capture stage, with the theme and
   the forced state of the call.
3. The preview frame adds a `<script>` for `/vendor/axe-core/axe.min.js`.
   Then it runs axe-core on `#pyro-preview`. Studio loads axe-core only
   during an audit, and only into the frame of the cell. The page-level
   `region` rule is off.
4. The frame uploads a compact JSON to `POST /capture/:id`. It has the axe
   version and the counts. For each violation, and for each check that needs
   review, it has the rule `id`, `impact`, `help`, `helpUrl` and nodes. A node
   has `target`, `html` (at most 300 characters) and `failureSummary`. The
   server keeps at most 10 nodes per rule.

With `all: true`, the tool audits every cell of a component, or of the library
when the call has no component. It returns one summary entry per rule, with
the cells where the rule fails and the first failing node. It audits at most
`limit` cells (default 40, at most 200) and stops after 240 s. The `skipped`
list gives the cells that it did not audit, and why. A cell that fails in the
browser goes in `errors`, and the run continues.

axe-core is the one third-party script that Studio serves, and only for
checks. Studio cannot always fetch it. Then `/vendor/axe-core/axe.min.js`
answers 404 with the steps to install it, and the tool returns the same
message.

Keep the Studio tab visible while an agent captures. A hidden or minimized tab
may stop painting.

## MCP

The streamable HTTP endpoint is `/mcp` on the Studio server. `mix pyro.mcp` runs
the server over stdio, but stdio cannot capture: the browser talks only to the
Studio server. Use HTTP for `screenshot`, `contact_sheet`, `snapshot`,
`a11y_audit`, `compare` and `accept_baseline`.

`list_directives` lists the directives, handlers and functions that a
template can write, with their docs (`prefix` filters them by name): the
completion list for an agent that writes a template.

## Agent requests

Studio runs a coding agent over the Agent Client Protocol (ACP,
`arbor_acp`): `Pyro.Studio.Agent` starts it and sends it Studio's requests.

- **Sessions.** Each plan and each component has its own conversation with
  the agent: an ACP session in the workspace, opened by its first request.
  A page's agent panel shows only its own session. The panel's *Compact*
  asks the agent to compact the context (`/compact`, for agents that have
  it; the agent also compacts by itself when the context fills up). The
  panel shows how full the context is, what the conversation has cost, and
  each request's tokens and cost, as far as the agent reports them; for
  Claude Code the context and cost come from its session log
  (`Pyro.Studio.Agent.ClaudeLog`), because the adapter's figure sums a
  turn's model calls. It also shows whether the agent has Studio's MCP
  server (from Claude Code's report when a session starts) and warns when
  it does not, with what Studio's MCP server has served
  (`Pyro.Studio.MCP.Stats`: clients, tool calls, failures, the last call).
  *Reconnect MCP* restarts the conversation's agent process (the
  conversation resumes), so it connects to the server again. The agent
  starts only after `/mcp` takes connections (up to `:mcp_timeout`, 30 s),
  because Claude Code connects to its MCP servers when it starts. *Clear* ends the
  conversation and removes its requests; the next request starts a new one.
  Studio saves the session ids in `.pyro-studio/sessions.json`, so after a
  restart (of Studio or the agent) a session resumes its conversation; a
  session idle for 15 minutes is closed in the agent, to free its process,
  and resumes on its next request.
- **Studio to the agent.** The Fix, Review and Ask buttons, annotations,
  new-component prompts and the plan actions call
  `Pyro.Studio.Agent.ask/3`. The first request starts the agent. Requests go
  to it one at a time (across sessions too, because they edit the same
  files), each as a prompt with a `<studio-request>` block whose attributes
  are `kind`, `request_id`, `component` and `file` (annotations add
  `annotation_id`, `story` and `cell`). The first prompt of a session also
  says what Studio is and what the conversation is about.
- **The agent to Studio.** What the agent streams back is the request's
  transcript in the agent panel: its messages and the tools it runs, with
  their status. The request is done when the prompt ends.
- **Permissions.** When the agent asks to run a tool, the request shows the
  agent's choices (Allow, Reject, ...) and the agent waits for one, up to 30
  minutes. `permissions: :allow` or `:deny` answers for you.
- **Cancel.** A queued request is never sent; a running one is cancelled in
  the agent. Requests live in memory only; the conversations live in the
  agent.

The toolbar shows the agent's name and state (*starts with the first
request*, *starting*, *ready*, *stopped*). *Stop* and *Restart* stop the
agent's process; the sessions resume after the restart.

### Configuring the agent

`config :pyro_studio, :agent` in `config/local.exs` (imported by
`config/config.exs` when it exists, not committed). Without `:command` or
`:adapter`, there is no agent and the buttons send nothing.

```elixir
import Config

# An agent with a native ACP mode.
config :pyro_studio, :agent, command: ["gemini", "--acp"]

# Claude Code, Codex, Pi or ZCode through arbor_acp_adapters.
config :pyro_studio, :agent,
  adapter: Arbor.ACP.Adapters.ClaudeSDK,
  adapter_opts: [cli_path: "/path/to/claude"]
```

The options are `:command`, `:adapter` and `:adapter_opts`, `:name` (the
label in Studio), `:cwd` (the session directory, by default the workspace),
`:permissions` (`:ask`, `:allow` or `:deny`), `:mcp` (give the agent
Studio's MCP server, default `true`), `:sessions_path` (where the session
ids are saved; `false` saves none), `:idle_timeout` (milliseconds; `false`
keeps idle sessions open), `:max_running` (requests at once, default 1) and
`:client_opts` (more `Arbor.ACP.Client` options). Studio attaches its MCP server where the agent
takes it: at launch for Claude Code (from `.pyro-studio/mcp.json` in the
session directory, so a sandbox that mounts only that directory sees it), as a
trusted session server for Codex and ZCode, and in the session for a native
agent that advertises HTTP MCP. Restart the agent from the toolbar after a
change to the config file has been loaded (restart Studio).

## New components

*New component* in the sidebar opens a form. Studio runs
`mix pyro.gen.component` in the library with the form values: the module, an
optional name, description and guide, and *Start from*, which is
the blank template or a copy of an existing component. The task writes the
module and adds it to the library. Studio then regenerates and selects the
new component.

The *Prompt for the agent* field is optional. When it has text, Studio queues
it for the agent as `kind="create"` after the generator finishes, with the
new module and file. The field grows with its content (`field-sizing: content`).

An agent can do the same with the `scaffold_component` MCP tool.

*Remove…* in the component header asks first, then runs
`mix pyro.remove.component`. The task deletes the component file and its
controller file, and takes the module out of the library. It refuses when
another component nests the component. The next generator run removes the
generated files.

## Preview sizes

Each preview frame follows its content. The preview reports its height again
when the content changes, and it counts open popovers and dialogs, which take
no room in the page. *Open* in a cell caption shows the story full size in a
new tab.

## Annotations

Annotations let you point at a part of a preview and tell the agent what to change.

**Key.** Hold the annotate key over any story preview. The default is Alt
(Option on macOS). The toolbar's *Annotate key* control picks Alt, Shift+Alt or
Meta. Studio keeps the choice in `localStorage` and sends it to every preview.
If your window manager moves windows with Alt+drag, pick Shift+Alt or Meta.

**Gestures.**

1. While the key is held, the cursor is a crosshair. The element under the
   pointer has an outline and a label, such as `pyro-button::part(base)`. The
   hit test goes through open shadow roots. Release the key to stop.
2. Click to select that element's box, or drag to draw a region.
3. The selection becomes a box with 8 handles. Drag the box to move it, drag
   a handle to resize it, or press the arrow keys (1 px, Shift: 10 px) while
   the comment field has no focus. The box stays inside the preview and is at
   least 8x8 px. A changed box counts as a region, and its element context is
   collected again from the final box.
4. A popover asks "What do you want changed here?". The field grows with the
   text. Enter sends, Shift+Enter adds a line, Escape cancels. Escape cancels
   at any step. On Send, Studio takes the picture of the final box, then saves.
5. A numbered marker stays on the preview while the annotation is open. Click
   it to read the comment and the agent's replies. Orange is pending, blue is
   acknowledged, red (pulsing) is a question, grey is queued.

The Studio page lists the selected component's annotations next to the
agent panel, with *Dismiss* and *Reopen*. *Clear closed* in the panel
heading deletes the component's resolved and dismissed annotations and their
pictures at once, after a confirm.

**What is captured.**

- The story context: component, tag, module, source file, story, cell,
  theme, state, preview width and page URL.
- The selection: its rectangle in the preview's CSS pixels, and its kind
  (`element` or `region`).
- The elements: the clicked element, or for a region the element at its
  center plus every Pyro host and part that overlaps it (at most 12). For each
  one: the composed path through shadow roots
  (`pyro-dropdown › ::part(surface) › pyro-button › ::part(base)`), the nearest
  Pyro host's tag and attributes, the part name, tag, id, a short text, the
  host's `data-state` if present, a fixed list of computed styles, and the
  `--pyro-*` and `--_*` custom properties that the browser lists on the element
  (only `--pyro-*` values that differ from the document root).
- Nearby text and selected text.
- The marker anchor: the element path, the click position as a fraction of
  the element's box and the index among matching elements. After a re-render
  the marker finds the element again; else it uses the stored point.

Strings, lists and nesting are bounded in the browser and again on the server.

**The picture.** It is taken on Send, of the final box. The annotate UI hides
(`visibility: hidden` on its shadow host), and when capture is on the Studio
tab grabs one fresh frame and crops the box plus 8 px; then the UI comes back. The preview is a normal story iframe, not the
capture stage, and Element or Region Capture would show only the stage. So
Studio lifts that restriction for the grab (`restrictTo(null)` or
`cropTo(null)`), crops the full-tab frame on a canvas, and restores the stage
crop afterwards. Grabs and agent captures share one queue. The annotate UI
lives in its own shadow root and hides during the grab, and so does the
capture stage. The popover says "A picture of the selection is attached when you send." When
capture is off, it says "Enable capture to attach a picture." and the
annotation has no picture.

**Delivery.** The Studio page posts the annotation to `POST /annotations`
(multipart: `annotation` JSON and an optional `image` PNG). The route needs
the page's CSRF token. `Pyro.Studio.Annotations` saves it and calls
`Pyro.Studio.Agent.ask/3` with kind `annotate`. The `<studio-request>` block
also has `annotation_id`, `story` and `cell`. The body quotes the comment,
names the story and lists the element paths with key styles. It ends with
"Call get_annotation(id) for the full context and the image." Until the agent
takes it, the UI shows "queued". Without an agent, the annotation is saved
and not sent.

When the agent's prompt ends, its last message joins the annotation's thread
and resolves it. The MCP tools are `get_annotation` (the JSON context and the PNG as an image
block), `list_annotations`, `resolve_annotation` and `dismiss_annotation`.
Status changes are guarded: pending, then acknowledged, then resolved or
dismissed. *Reopen* sends a closed annotation to the agent again.

**Storage and privacy.** Each annotation is a JSON file under
`_build/pyro_annotations/`, with its PNG next to it. Resolved and dismissed
annotations are deleted after 7 days (`:annotations_retention_days`), and at
most 200 are kept (`:annotations_max_closed`). Images stay on this machine: in
Studio's `_build` directory and in the agent session that asks for them.
Nothing is uploaded anywhere else.

## Tests

```sh
mise exec -- mix test                         # ExUnit, with the browser tests
mise exec -- mix test --exclude browser       # without headless Chromium
mise exec -- mix test test/pyro_studio/specs  # only the browser specs
mise exec -- mix test --include pixels        # also the pixel comparison
mise exec node@26 -- node --test test/js/     # pure JS helpers
```

The browser tests (`@moduletag :browser`) need the `playwright` executable and
the browser and fonts from `mise run browsers`.

**Conformance.** Three tests check every story cell and expectation of the
workspace's `dist/` (`Pyro.Studio.Conformance`). `conformance_test.exs` needs
Node but no browser: Solid's server build renders each cell, and pyro's
`checks.js` runs on that HTML and on the LiveView HTML in happy-dom (the checks
hold, the trees are equal). `conformance_browser_test.exs` opens each cell in
both targets and both themes, 8 pages at a time (`PYRO_CONFORMANCE_CONCURRENCY`):
the preview renders, nothing is logged, the two pages' trees are equal after
their effects and controllers ran, and axe passes on the LiveView page.
`conformance_pixels_test.exs` compares the targets' screenshots; it is tagged
`:pixels`, excluded by default, and runs with `mix test.pixels`: before a
release, and in CI on a `v*` tag.

**Browser specs.** `test/pyro_studio/specs/` holds interaction specs for the
overlay and drag components: Dialog (and its drawer), ConfirmDialog,
CommandPalette, Popover, Menu, KanbanBoard, Gantt, and the reorder of List
and CardGrid. Each opens a story preview of the workspace's `dist/` in
headless Chromium, and drives it with the real mouse and keyboard
(`Pyro.Studio.Spec`, `Pyro.Studio.Browser`). A spec is written once and runs
for each target in `Pyro.Studio.Spec.targets/0`, so it can become the parity
check across outputs. Today the only target is `elements`, the custom
elements in Studio's preview pages. After the run,
`Pyro.Studio.Spec.Formatter` writes the results to
`_build/browser_specs.json`, and the `spec_results` MCP tool reads them.

ExUnit tests answer capture requests with a fake agent process that uploads
through the real endpoint. The unit tests use a fake axe-core package in
`test/fixtures/axe-core`. The browser test of `a11y_audit` loads the real one
into a preview page in headless Chromium, and fetches it on the first run. The browser side (getDisplayMedia, cropping, frame
grabbing) needs a manual check in a real browser. The same holds for the
annotate UI: the node tests cover its pure parts (hit-test descent, paths,
marker re-location, rectangle math, payload bounds) on a fake shadow tree.
