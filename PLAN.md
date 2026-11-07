# Pyro — Implementation Plan

Nov 6, 2026 · @Frank Polasek Dugan III

## Overview

Pyro is a ground-up rewrite: one set of Spark DSL modules describes each component, and generated code delivers it to every target. The core output is a library of standard custom elements with theme tokens. Adapters generate LiveView and Hologram components from the same description. Each other framework gets its own adapter, a Spark extension, built later by the Pyro team or the community.

**Opinionated by design.** Pyro is a cohesive foundation for applications, primarily those built with pyro\_maniac. It is not a toolkit for every way to build components. It stays complete in features, but where flexibility and cohesion conflict, Pyro chooses cohesion. In practice:

- **One way to do each thing.** For example: components use roles, not raw colors; styles propagate only when declared; adapters render natively unless a component asks for an element, with a reason.
- **Strict defaults that fail at compile time.** Contrast, propagation, glossary terms and error coverage are errors, not suggestions.
- **pyro\_maniac sets the priorities.** A feature or component goes on the roadmap because pyro\_maniac applications need it, not because another library has it.
- **Few, explicit escape hatches.** A raw `stylesheet`, a JS `controller` and `raw` CSS exist for real gaps, and anything that uses them is easy to find and review.

**Goals**

- One source of truth per component: its contract (props, events, slots, parts, tokens, form behavior) and its template, both in Spark DSL.
- Framework-agnostic custom elements as the primary artifact, plus a Custom Elements Manifest (`custom-elements.json`).
- Theming through CSS custom properties and `::part`, so it works the same in every framework.
- Generated, never hand-written, wrappers for each framework.
- Server-rendered Declarative Shadow DOM produced from Elixir, with no Node SSR step.

* No third-party JavaScript. The elements runtime, the LiveView bridge and the Studio client are hand-written and bundled with esbuild through the Hex `esbuild` package, so no Node toolchain is needed to build. Framework JavaScript (LiveView, Hologram) is a peer, never bundled.

**Non-goals**

- No HEEx-like or string template language. Templates are Spark DSL entities.
- No compiling arbitrary Elixir logic to JavaScript. Behavior beyond simple declarative state goes in JS controllers.
- No polyfills for platform features that are not shipped natively.
- No React, Vue or other framework adapters in v1. Adapters for them are Spark extensions that come later, from the Pyro team or the community.
- No support for every component authoring style. Options that only add flexibility, without serving pyro\_maniac applications, stay out.

**Principles taken from prior art**

- Separate the contract from the implementation early. Adobe's Spectrum had to rewrite into a "2nd gen" to get this split.
- Generate wrappers from the contract. Hand-maintained wrappers (AgnosticUI v1) and generators built on loose metadata (Stencil output targets) both drifted.
- Make inputs form-associated from day one. Forms are where most web component libraries came up short.
- Keep accessibility relationships (label to input, `aria-labelledby`) inside one shadow root until Reference Target ships in Safari and Firefox.

**Clean start.** No code carries over from the current repo, including the existing `Pyro.Design`. The earlier template experiment informs the shape of the DSL only, and the design layer is designed from scratch (see Design layer).

## Architecture

Every output is generated from one intermediate representation (IR), and no emitter or adapter reads Spark state directly. Adding a target means adding an emitter, not touching the DSL.

&#91;embedded content: Pyro architecture · DSL to IR to emitters\]

Component modules and the library module compile to the IR. `mix pyro.gen` then runs the core emitters, followed by the adapter emitters that build on their output.

### Workspace: poncho layout

The repo is a poncho: sibling Mix projects linked by path dependencies, each with its own `mix.exs` and build. The tooling never compiles the component library into its own VM, so a broken component cannot take down the previewer or the MCP server. Each output is also published as its own package.

```
pyro/
  pyro/                     one integrated package: component DSL, design layer, CSS DSL,
                            IR, verifiers, Pyro.Emitter, mix pyro.gen
  pyro_live/                LiveView framework adapter
  pyro_hologram/            Hologram framework adapter
  pyro_studio/              previewer + MCP server (dev only)
  pyro_components/          Pyro's own component library and design (Pyro.Components)
  pyro_maniac/              pyro_maniac, folded in later: Ash resource UI built on Pyro
  dist/                     generated, publishable output; no Spark needed to use it
    pyro_components_live/   Hex: HEEx components, CSS, JS bridge
    pyro_components_hologram/ Hex
    npm/                    @pyro/elements
  js/                       hand-written JS, no third-party packages: runtime, live bridge, Studio client
  testbeds/                 phoenix (LiveView, Hologram; uses dist/ packages only)
```

| Project | Depends on | Published as |
| --- | --- | --- |
| `pyro` | spark | Hex `pyro` |
| `pyro_live`, `pyro_hologram` | pyro | Hex, used at generation time only |
| `pyro_studio` | pyro, anubis\_mcp, bandit | Hex `pyro_studio`, dev only |
| `pyro_components`, `pyro_maniac` | pyro, adapters | Not published as DSL by default |
| `dist/*` | phoenix\_live\_view or hologram only | Hex and npm, one package per framework |

**Compile isolation.** Studio runs generation in the library's own OS process through a `Port` (`mix pyro.gen --diagnostics json`). Inside that process, `Kernel.ParallelCompiler.compile/2` with `return_diagnostics: true` collects errors per file. It then emits output for every component that compiled and reports the rest as diagnostics. Studio keeps serving the last good output of a broken component and shows its errors next to the preview.

**Precompiled packages.** `dist/` packages contain only generated Elixir, CSS and bundled ESM, so consumers compile no Spark DSL and need neither `pyro` nor Spark. They are versioned with their library, while core and adapters are versioned on their own. The testbeds depend on `dist/` through path dependencies, so tests always run against what gets published.

## Template DSL

Templates are entirely Spark. Each HTML element macro expands to one recursive `tag` entity, and an element's attributes, events and slots are child entities in its body. This follows the earlier experiment. Attributes are entities rather than keyword options, so element names and attribute names cannot collide.

### Example: dropdown, from the earlier experiment

```elixir
defmodule Pyro.Components.Dropdown do
  use Pyro.Component,
    design: Pyro.Components.Design

  component do
    name :dropdown
    description "Temporary floating surface anchored to a trigger."
    guide "Contains action menus or arbitrary content."

    template do
      div do
        globals :rest
        bind :id

        component Pyro.Components.Button do
          bind :popovertarget, id_of(:surface)
          attr :intent, "action"
          slot :trigger, required?: true
        end

        div do
          internal_id :surface
          attr "popover"
          part :surface

          slot :inner_block, required?: true
        end
      end
    end

    style ~CSS"""
    [part~="surface"] {
      background: --color(neutral, base);
      border-radius: --radius(container);
      box-shadow: --shadow(floating);
    }
    """

    prop :id, :string do
      required? true
      doc "DOM id for the dropdown element."
    end
  end
end
```

### Entities inside an element body

| Entity | Meaning | Custom element output |
| --- | --- | --- |
| `bind name` / `bind name, value` | Dynamic only: the prop of the same name or an `expr` | Reactive attribute or property |
| `attr "name"` / `attr name, value` | Literal (static) attribute; a literal passed to `bind` is a compile error | Written once |
| `globals :rest` | Where framework-level global attributes land | Host attributes; `attr :rest, :global` in LiveView |
| `on event, action` | DOM event to `emit`, `action` or controller `call` | Listener |
| `part name` / `ref name` | `::part` exposure / controller handle | `part="..."` |
| `slot name, required?:` | Slot outlet, which also declares the slot | `<slot name="...">` |
| `component Module do ... end` | Nested Pyro component; `bind` sets its props, `slot` forwards content | Its `pyro-*` tag in this shadow tree |
| `text`, `show expr`, `each expr, as:` | Text, conditional and repeated content | Text node, conditional and list blocks |

None of these entity names is an HTML element except `slot`, which is the outlet itself.

Boolean options always end in `?`, both as keywords (`required?: true`) and inside blocks (`required? true`), following Spark and Ash conventions. Generated Phoenix code still uses Phoenix's own `required: true`.

### Element macros

`Pyro.Template.HTML` generates one macro per HTML5 element, and each expands to `tag :name do ... end`. There is no macro for `script`, `style` or `template`, and a void element (`input`, `img`) with a body is a compile error. A `div` macro conflicts with `Kernel.div/2`, so `use Pyro.Component` imports `Kernel` without `div: 2`.

### Expressions

`expr/1` captures quoted Elixir, and a verifier allows only a subset of it:

- prop and state names as bare variables, and literals
- `<>`, comparisons, `and` / `or` / `not`, `if` / `else`
- a short allow-list of `String` functions

The SSR renderer evaluates that AST directly in Elixir, and the Elements emitter translates the same subset to JavaScript. Anything outside the subset is rejected at compile time.

`expr` is data, as in Ash. Each operator and function is a module with one implementation per target: Elixir for HEEx and Hologram, JavaScript for the elements runtime and `pyro-live.js`, and `Phoenix.LiveView.JS` commands where the expression fits them. An adapter lowers an expression only through these implementations, so every expression either lifts to native code or fails compilation with a clear error. `server(...)` marks a sub-expression that must run on the server in adapters that split state.

### References across components

`bind :popovertarget, id_of(:surface)` points from the nested button into the dropdown's own shadow root. ID references cannot cross shadow roots, and Reference Target is only in Chrome.

The IR records which attributes are ID references (`popovertarget`, `commandfor`, `aria-controls`, `for`). When one crosses a component boundary, the emitter sets the element-reference property instead (`popoverTargetElement`, `commandForElement`, `ariaControlsElements`). That works when the target is in an ancestor tree, as the surface is here; Phase 0 checks each attribute in each browser.

**Internal IDs.** `internal_id :surface` names an element so other parts of the component can refer to it, and `id_of(:surface)` is that reference. The output depends on the render mode:

- Light DOM renders the ID as `#{id}-surface`, so it is unique on the page; the reference is a plain ID attribute.
- Shadow DOM renders it as `surface`, because each shadow root scopes its own IDs. A reference inside the same root is an ID attribute; one across shadow roots becomes an element-reference property, as above.

Authors never build ID strings by hand, so the same template works in both modes.

### Styling, sigils and variants

- The template holds no styles. All styling is in the `style` option of `component`: one `~CSS` value, set once, at the top level of the component only, and validated against the template's parts (see CSS DSL).
- `concept :control, variant: expr(variant), intent: expr(intent)` on an element applies a design concept to that element's part and generates its styles (see Concepts in Design layer).
- Values use the `~CSS` sigil (see CSS DSL): `~CSS"--color(secondary, base, 75%)"` compiles to a generated `--pyro-color-secondary-base-75` holding `oklab(from var(--pyro-color-secondary-base) l a b / 0.75)`, and every token is checked against the `design:` module.
- `variant :intent, :action do ... end` adds a reflected `intent` enum prop and per-variant component tokens. Shadow DOM output is `:host([intent="action"]) { --bg: ... }`; `prefix "is"` names the class (`is-action`) used for light-DOM and LiveView output.

## Component contract DSL

The contract is what every adapter reads: props, state, events, form behavior and tokens are declared, and slots and parts are derived from the template. Verifiers reject contracts that some adapter could not express, before any code is generated.

### Entities in the `component` section

| Entity | Options | Notes |
| --- | --- | --- |
| `name`, `description`, `guide` | strings | Source for docs and usage rules (see Documentation and usage rules) |
| `prop name, type do ... end` | `default`, `values`, `reflect?`, `attribute?`, `required?`, `doc` | `attribute? false` marks property-only data (lists, maps) |
| `event name do ... end` | `detail`, `model?`, `doc` | `model? true` makes it the v-model / two-way event |
| `variant name, value do ... end` | `prefix`, `description`, `guide`, `token` | A concept usually supplies the look of each variant |
| `state name, type` | `default`, `held` (`:client` or `:server`) | Internal reactive state; never part of the public API |
| `action name do ... end` | `set`, `emit`, `toggle_state` | Declarative state changes, compiled to JS |
| `form do ... end` | `associated?`, `value`, `validity` | Generates `ElementInternals` wiring |
| `provide`, `isolate`, propagate | see Propagation | Explicit style flow to and from nested components |
| `template do ... end` | element macros | See Template DSL |
| `style ~CSS"""..."""` | Option of `component`, not an entity; set once | See CSS DSL |
| `stories do ... end` | `story`, `matrix` | See Pyro Studio |
| `controller "file.ts"`, `shadow` | `:open` default, `:none` for light DOM | Tag name comes from the library prefix plus `name` |
| `custom_property name, type do ... end` | `description, guide, themeable?` | Public styling value, namespaced per component; see Component custom properties |

### Types

Prop and detail types map one-to-one onto adapter types:

| Pyro type | Attribute form | TypeScript | LiveView `attr` |
| --- | --- | --- | --- |
| `:string` | as is | `string` | `:string` |
| `:boolean` | presence | `boolean` | `:boolean` |
| `:integer`, `:float` | decimal | `number` | `:integer`, `:float` |
| `:atom` with `values:` | string | string union | `:atom, values:` |
| `{:list, t}`, `:map` | JSON (only if `attribute: true`) | `T[]`, `Record` | `:list`, `:map` |

### Verifiers

- Event names are snake\_case atoms and are emitted as kebab-case DOM events. This keeps the events easy to bind from any framework that uses the elements directly.
- An event must not reuse a native DOM event name (`click`, `input`, `change`, `focus`) unless it is the native event re-dispatched.
- A complex type (`list`, `map`) must be `attribute: false` or explicitly allow JSON attributes.
- Every `prop/1`, `state/1`, `action/1`, `emit/1` and `call/1` in the template points to a declared entity.
- Part and slot names are unique, and `slot :default` appears at most once.
- A `form associated` component has a `value` source and a `name` prop.
- A `<label>` and its control live in the same shadow root. This avoids depending on Reference Target, which Safari and Firefox have not shipped.
- `token ref:` values exist in the global token set.

### Example: form-associated text field

```elixir
defmodule Pyro.Components.TextField do
  use Pyro.Component, design: Pyro.Components.Design

  component do
    name :text_field
    description "Single-line text input with label and error."

    prop :name, :string
    prop :label, :string do
      required? true
    end
    prop :value, :string, default: ""
    prop :error, :string

    event :value_change do
      detail value: :string
      model? true
    end

    form do
      associated? true
      value expr(value)
    end

    template do
      label do
        part :label
        attr :for, "input"
        text expr(label)
      end

      input do
        part :input
        attr :id, "input"
        bind :value
        bind :name
        bind :aria_invalid, expr(error != nil)
        on :input, emit(:value_change, value: :target_value)
      end

      show expr(error) do
        p do
          part :error
          attr :role, "alert"
          text expr(error)
        end
      end
    end
  end
end
```

The generated element re-dispatches native `input` and `change` events from the host so that LiveView's `phx-change` picks them up.

### Form metadata for frameworks

Native `input` and `change` events cover most framework needs, but each framework has quirks that events alone do not serve. The `form` section therefore records enough metadata in `%Pyro.IR.Form{}` for every adapter to reproduce native input behavior exactly.

| IR field | Meaning | Quirk it serves |
| --- | --- | --- |
| `name_prop`, `value_prop` | Which props hold the field name and current value | LiveView `field={@form[:email]}`; Hologram form bindings |
| `value_type`, `serialize` | How the value becomes `FormData` entries (string, `File`, list) | `phx-change` and `phx-submit` payloads match a native input's |
| `cardinality` | `:one` or `:many` | Phoenix needs `name[]` for multiple values; checkbox groups and multi-selects |
| `input_event`, `commit_event` | Which event fires on each edit and which on commit | `phx-change` uses input; a later React adapter maps `onChange` to input; Vue `.lazy` maps to commit |
| `model_event` | The event for two-way binding | Hologram synchronized inputs; later Vue `v-model` and React controlled inputs |
| `default_source` | Where the reset value comes from (the `value` attribute, as with native inputs) | `formResetCallback`; LiveView `type="reset"` buttons |
| `focus_guard` | Ignore a server value patch while the user is typing | LiveView does not patch focused native inputs; custom elements must copy that |
| `constraints`, `validity` | Required, min, max, pattern and custom validity | `setValidity`, `:user-invalid` styling, native validation UI |
| `error_prop` | Server errors for display only; they never block submit | LiveView changeset errors and `_unused_` feedback |
| `disabled_prop` | Disabled state, including from a disabled `<fieldset>` | `formDisabledCallback` |
| `restore` | Value restored by back/forward cache and autofill | `formStateRestoreCallback` |
| `upload` | The field takes files | LiveView uploads need `live_file_input`, so the LiveView adapter renders that natively |

Pyro holds an opinion here: there is one form model, native-input semantics, and every adapter maps it to its framework. No adapter adds a form model of its own.

**Form conformance suite.** Every form component runs a generated suite next to a native `<input>` reference in each adapter's testbed:

- typing, committing, submitting and resetting give the same `FormData`
- a disabled `<fieldset>` disables the component
- back/forward restore and autofill restore the value
- LiveView: the `phx-change` payload equals the native payload, `_unused_` fields included
- LiveView: a server patch during typing does not overwrite input, and form recovery after a reconnect keeps values
- Hologram: synchronized inputs round-trip

## DSL error messages

Every DSL error tells the author what is wrong, where it is, what they probably meant and how to fix it, and each one has an exact-match test. The pattern comes from pyro\_maniac (`PyroManiac.Dsl.Error` and `PyroManiac.Test.DslError`) and moves into Pyro core. pyro\_maniac then uses it from upstream.

### Anatomy of an error

```
[Pyro.Components.Dropdown]
component -> template -> div -> component -> bind defined in <FILE:LINE>:
  bind :popovertarget uses the unknown prop :idd.

  Did you mean:
    * :id

  Fix: declare `prop :idd` or use a declared prop.
│
<LINE> │          bind :popovertarget, expr(idd <> "-surface")
│          ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
│
└─ <FILE:LINE>: (file)
```

`Pyro.Dsl.Error.build/1` and `raise!/1` take these fields:

| Field | Rule |
| --- | --- |
| `:module`, `:path` | Spark path with entity names; template paths name each element (`template -> div -> component -> bind`) |
| `:location` | Required. From `Spark.Dsl.Entity.anno/1`, `property_anno/2` or `Transformer.get_opt_anno/3`, so the snippet points at the exact line |
| `:why` | One STE sentence with the offending values inlined |
| `:suggestions` | From `did_you_mean/3`: Jaro similarity of at least 0.75, at most 3 names, ties sorted by name so output is deterministic |
| `:fix` | Only when the fix is not obvious from `:why` |
| `:code` | New: a stable atom such as `:unknown_prop`, used by docs, tests and tooling |

The same structure reaches every surface. `mix pyro.gen --diagnostics json` and the MCP `validate` tool return the fields as data, Studio shows them over the preview, and the terminal shows the rendered text above.

### Errors beyond the component DSL

- **Design layer.** A contrast failure gives the role, theme, mode and measured ratio, and suggests the nearest palette step that passes.
- **CSS DSL.** An unknown `token`, `part` or `state` suggests names from the design module or the component's IR.
- **Propagation.** An inherited property on a part with a slot, not listed in `propagate`, explains both choices and what each one does.
- **Expressions.** A form outside the `expr` subset names the form and lists the allowed ones.
- **References across components.** An ID reference that cannot resolve names both components and the attribute.

### Testing

`Pyro.Test.DslError` ships in `pyro` (not only under `test/`), so pyro\_maniac and third-party libraries use the same helpers:

- `assert_dsl_error expected do defmodule ... end end` matches the whole rendered message, source snippet included. Paths become `<FILE:LINE>` and line numbers `<LINE>`, so tests survive edits that move code. A regex form exists for loose matches.
- `assert_dsl_warning` covers verifier failures, which Spark emits as warnings rather than raising them.
- Spark's stderr output is captured and discarded, so test output stays clean.
- Test files set `Code.put_compiler_option(:debug_info, true)` so source annotations are present.

**Coverage is enforced.** `Pyro.Dsl.Error.codes/0` lists every code with a short description. A meta-test fails when a code has no `@tag dsl_error: code` test, or when a raise site has no `:location`. The docs emitter turns the same list into `documentation/errors.md`, an error index written in STE and added to HexDocs.

## IR and core emitters

A final transformer turns each component's DSL state into one plain `%Pyro.IR.Component{}` struct, and every emitter reads only that struct. Adapters then don't depend on Spark internals, and the IR can be snapshot-tested.

### IR shape

```elixir
%Pyro.IR.Component{
  module: Pyro.Components.Button,
  tag_name: "pyro-button",
  shadow: :open,
  props: [%Pyro.IR.Prop{name: :variant, type: {:enum, [:primary, :ghost]}, reflect: true, ...}],
  state: [...],
  events: [%Pyro.IR.Event{name: :press, dom_name: "press", detail: [], model: false}],
  slots: [%Pyro.IR.Slot{name: :icon}, %Pyro.IR.Slot{name: :default}],   # derived
  parts: [:base, :label, :spinner],                                     # derived
  actions: [...],
  form: nil | %Pyro.IR.Form{},
  tokens: [...],
  template: [%Pyro.IR.Node.Tag{name: :button, attrs: [...], on: [...], children: [...]}],
  stylesheet: "button.css",
  controller: nil,
  adapter_opts: %{live_view: [...], hologram: [...]}
}
```

The transformer stores the struct with `Spark.Dsl.Transformer.persist/3`, and `Pyro.Component.Info.ir/1` reads it back. A library module (`use Pyro.Library, components: [...]`) gives emitters the full component list and the global token set.

### Emitter behaviour

```elixir
defmodule Pyro.Emitter do
  @callback emit(library :: Pyro.IR.Library.t(), opts :: keyword()) ::
              [{path :: Path.t(), contents :: iodata()}]
end
```

`mix pyro.gen` runs every configured emitter and writes only the files that changed. Emitters are pure, so they are tested by comparing returned files against snapshots.

### Core emitters

| Emitter | Output | Notes |
| --- | --- | --- |
| Elements | `pyro-*.js` per component, `index.js` | Templates compile to direct DOM code on the hand-written Pyro runtime (no Lit). Each `on` action becomes a method; `actions` become state mutations. |
| Manifest | `custom-elements.json` | Standard schema, so live\_elements, Storybook and editor tooling work unchanged |
| Tokens | `tokens.css`, `themes/*.css` | Design module in, DTCG JSON exported, `--pyro-*` custom properties out, one block per theme selector |
| Types | `pyro.d.ts`, `HTMLElementTagNameMap` entries | For TypeScript users of the plain elements |
| SSR | `Pyro.SSR.<Component>` Elixir modules | Renders the host tag, a `<template shadowrootmode="open">` with styles and shadow tree, then the light-DOM children |

### Server rendering decision

The SSR emitter walks the same IR as the Elements emitter, so server and client markup come from one tree. It also writes hydration markers, and the Pyro runtime adopts the server-rendered shadow root instead of rendering again. Focus and input typed before the upgrade therefore survive.

Microsoft WebUI is the reference design for the hydration markers.

### Pyro runtime

The Pyro runtime is a small, hand-written ES module that every generated element imports. It has no dependencies.

- **Base class.** `PyroElement` handles props and attribute reflection, `ElementInternals` form association, `CustomStateSet` states, `adoptedStyleSheets` and event dispatch.
- **Updates without a virtual DOM.** The emitter knows every binding in the template, so it generates one small updater per binding. A prop change runs only the updaters that read that prop.
- **Hydration.** The runtime walks a server-rendered shadow root once, using the SSR markers, attaches listeners and updaters, then removes the markers.
- **Controllers and bridges.** It provides the `PyroHost` handle for controllers and the hook point that the LiveView bridge uses from `connectedCallback`.

esbuild, through the Hex `esbuild` package, bundles the runtime and the generated elements into ES modules with code splitting.

## Design layer

A new `Pyro.Design` DSL owns every value the components use. Components reference only semantic roles and scales, never raw colors, so a theme can change any value without touching a component. Contrast is checked in every theme at compile time, before anything is generated.

### Layers of a design module

| Layer | Entities | Components may reference |
| --- | --- | --- |
| Palettes | `palette name, hue:, chroma:` or `color name, "oklch(...)"` | No |
| Roles | `role name do base / contrast / subtle / muted / accent end` | Yes: `--color(primary, base)` |
| Scales | `space`, `radius`, `type`, `shadow`, `motion`, `z` | Yes: `--space(3)`, `--radius(control)` |
| Themes | `theme name, extends:` with `remap` of roles | No (selected at runtime) |
| Modes | `mode :density`, `mode :contrast` | No (selected at runtime) |
| Functions | `functions do` | Yes |

### Example

```elixir
defmodule Pyro.Components.Design do
  use Pyro.Design, prefix: "pyro"

  colors do
    ladder do
      step :surface, light: 98, dark: 0
      step :zebra, light: 96, dark: 7
      step :subtle, light: 94, dark: 12
      step :muted, light: 90, dark: 18
      step :hover, light: 88, dark: 22
      step :active, light: 85, dark: 25
      step :selected, light: 84, dark: 30
      step :selected_hover, light: 80, dark: 34
      step :accent, light: 62, dark: 45
      step :contrast, light: 18, dark: 94
      step :contrast_muted, light: 42, dark: 72
      separate [:surface, :zebra, :hover, :muted, :selected, :selected_hover], min_delta_l: 2
      separate [:surface, :subtle, :hover, :active], min_delta_l: 2
    end

    role :neutral, seed: {:oklch, 0.6, 0.01, 260}
    role :primary, seed: {:oklch, 0.55, 0.16, 262}
    role :danger, seed: {:oklch, 0.55, 0.18, 25}
  end

  themes do
    theme :light, ladder: :light, default?: true
    theme :dark, ladder: :dark
  end

  scales do
    space base: {0.25, :rem}, steps: [0, 1, 2, 3, 4, 6, 8, 12, 16]
    radius control: {0.375, :rem}, container: {0.75, :rem}, pill: :infinite
    font_size body: fluid({0.95, :rem}, {1.05, :rem}), control: {0.875, :rem}
    line_height body: 1.5, control: 1
    duration fast: {120, :ms}, base: {200, :ms}
    easing standard: {:cubic_bezier, 0.2, 0, 0, 1}
  end

  modes do
    mode :density, [:comfortable, :compact], scale: [space: [compact: 0.75]]
    mode :contrast, [:standard, :more], media: "(prefers-contrast: more)"
  end
end
```

**Typed values, no CSS.** The design module uses only DSL values: numbers with units such as `{0.25, :rem}`, keywords, value functions such as `fluid/2`, and colors. It never takes `~CSS`. Pyro must know the meaning of each value to check contrast, to map each value to the properties it can set, and to export it. The values stay independent of HTML and CSS, so the same design module can drive the DTCG export and, later, emitters for other UI systems. Complex CSS, such as popovers and anchor positioning, stays in component `style`.

**Colors.** A color value is a tuple such as `{:oklch, 0.55, 0.16, 262}` or a color struct from a color library. The target is Kip Cole's `color` package (elixir-image/color), so its constructors and any sigils it provides work in the design module. That package is still in early development, so Phase 0 confirms its API. Pyro converts every color to OKLCH. One shared lightness ladder defines the 11 steps for light and dark. Each role gives a seed that sets its hue and chroma, and its steps come from the ladder. `separate` lists the steps that appear together, and a verifier checks their lightness separation in every theme.

**Prefix.** The design module's `prefix:` option names everything the emitters generate: custom properties (`--pyro-*`), classes (`.pyro-*`) and data attributes (`data-pyro-*`). Pyro's own components use `pyro`. An application's design module that extends `Pyro.Components.Design` sets its own prefix for what it adds. Nothing in a component hard-codes a prefix.

### Concepts

A concept is a named part of the design structure that applies across all components: for example `surface`, `control`, `row`, `badge`, `field`, `text`, `indicator`, `focus_ring` and `elevation`. The design module defines every concept. A component marks a part with a concept, and Pyro generates that part's styles from the concept's DSL values. Component `style` is then only for layout and small details.

Concepts are built on fixed color steps. Every role has the same steps: `surface`, `zebra`, `subtle`, `muted`, `hover`, `active`, `selected`, `selected_hover`, `accent`, `contrast` and `contrast_muted`. Intents map meaning to a role, so components never pick a role directly.

```elixir
intents do
  intent :neutral, role: :neutral
  intent :confirm, role: :primary
  intent :destroy, role: :danger
end

concepts do
  concept :control do
    description "An element that starts an action."
    guide "Use solid for the main action of a region and ghost for toolbars."

    radius :control
    block_size :control
    padding_inline :control
    border_width :control
    single_line? true
    focus_ring? true
    state :disabled, text: {:contrast, 40}

    variant :solid do
      fill :contrast
      text :surface
      state :hover, fill: {:mix, :contrast, :surface, 15}
    end

    variant :ghost do
      fill :none
      text :contrast
      state :hover, fill: :hover
      state :active, fill: :active
    end
  end
end
```

In a template, `concept :control, variant: expr(variant), intent: expr(intent)` on the `button` element generates every rule for that part: each variant and intent, each declared state (`:hover`, `:active`, `:focus-visible`, `:state(disabled)`), and idioms such as `single_line?` (`line-height: 1` and `min-inline-size: fit-content`). There is no shared concept stylesheet. The transformer adds the rules to the component's own CSS IR, so each component's output stays complete and self-contained.

Rules for concepts:

- Each concept owns a fixed set of properties. A part can have more than one concept only if their properties do not overlap, for example `control` and `elevation`.
- Component `style` that sets a property owned by the part's concept is a compile error. Change the look through the concept's options or in the design module.
- Every text-on-fill pair that a concept can produce, for every variant, intent and state, is checked for WCAG 2.2 AA contrast at compile time, including pairs from different roles.
- Concepts are only for Pyro components. Hand-written markup cannot use them, but it can use the same tokens through `tokens.css` and the DTCG export.
- `description` and `guide` are required on every concept and variant, as on every other design entity.

### Verifiers

- In every theme and mode, each role's `contrast` meets 4.5:1 against its `base` (WCAG 2.2 AA for text), and `accent` meets 3:1 (non-text UI). A failure is a compile error that reports the measured ratio.
- A component that references a palette directly is a compile error, so all color decisions stay in roles.
- Every theme resolves every role step, so nothing falls back silently.
- Token references in `~CSS` are checked against the design module, and each token's type must suit its property.

### Output

- `tokens.css` in the `<prefix>.tokens` layer, loaded in the document. `@property` registers typed tokens (`<color>`, `<length>`), so they can be animated and invalid values are rejected. `@property` only works at document level, so these rules stay out of shadow stylesheets.
- Roles that differ only between light and dark use `light-dark()` with `color-scheme`. Other themes become `@scope ([data-pyro-theme="..."])` blocks, and modes become attribute or media blocks.
- A DTCG JSON export, with one token set per theme, for Figma and other tools; TypeScript types; the MCP `design_tokens` tool; and a guidelines resource that includes the contrast report.

## Styling: cascade layers and @scope

All Pyro CSS lives in named cascade layers, and light-DOM styling uses native `@scope`. Consumers then override Pyro without specificity fights, and no build-time class hashing is needed. `@scope` has been Baseline since Firefox 146 shipped it in December 2025 ([web.dev](https://web.dev/blog/web-platform-12-2025)).

### Layer order

The tokens emitter declares the order once in `tokens.css`, and every component stylesheet repeats the same statement at its top:

```css
@layer pyro.reset, pyro.tokens, pyro.theme, pyro.components, pyro.utilities, pyro.overrides;
```

| Layer | Contents | Written by |
| --- | --- | --- |
| `pyro.reset` | Minimal `:host` and box-sizing resets | Pyro |
| `pyro.tokens` | Global `--pyro-*` custom properties on `:root` | Tokens emitter |
| `pyro.theme` | Theme overrides per `[data-pyro-theme]` region | Tokens emitter / app |
| `pyro.components` | Each component's stylesheet, wrapped automatically | Component authors |
| `pyro.utilities` | Optional state and size helpers | Pyro |
| `pyro.overrides` | App-level adjustments that should beat Pyro | App |

App CSS that is not in any layer beats all of these, so it needs no `!important`.

### Inside shadow roots

- Component styles come only from the `style` option of `component` (below). There is no raw stylesheet or raw CSS escape hatch: when components need something new, Pyro adds it. The elements emitter wraps the output in `@layer pyro.components { ... }`, and a verifier checks every token reference against the token set.
- One constructable stylesheet per component is shared through `adoptedStyleSheets`. The SSR emitter inlines the same CSS as a `<style>` inside the declarative shadow root.
- Internal states (`open`, `loading`, `invalid`) are exposed with `CustomStateSet` and styled with `:state()`. These are not attributes, so LiveView patching cannot overwrite them. Reflected attributes stay limited to public props.
- Each shadow tree has its own layer stack. Outside `::part()` rules still beat inner rules for normal declarations, whatever the layer, so `::part` remains the escape hatch for structure.

### Light-DOM components and slotted content

Components declared with `shadow: :none` get their stylesheet wrapped in a donut scope. The scope stops at nested Pyro hosts, which every Pyro element marks with `data-pyro`:

```css
@layer pyro.components {
  @scope (pyro-accordion) to (:scope [data-pyro]) {
    :scope { display: block; }
    summary { padding: var(--pyro-accordion-padding, var(--pyro-space-3)); }
  }
}
```

The same pattern lets a document-level `pyro.components` layer style slotted light-DOM content, such as prose inside a card, without leaking into nested components. Scoping proximity means the nearest scope wins, so a light theme region nested in a dark one resolves correctly.

**Selectors.** Component CSS targets only the host, parts, states, variants and slots (see Expected structure), so selectors cannot drift from the template. `@scope` donuts limit their reach in light DOM. In shadow DOM, `::part` is the public styling surface for every part that is not `exposed?: false`.

### Propagation: "scope here" vs "let this propagate"

Every style in Pyro either stops at the component boundary or propagates explicitly, and the DSL makes that choice visible. CSS can leak in two ways, and each gets its own control:

- **Selector reach.** A rule can match elements it was not meant for. `@scope` donuts control this.
- **Value flow.** Inherited properties (`color`, `font-*`, `line-height`) and custom properties flow to every descendant, including slotted content and nested components, even across shadow roots. `@scope` cannot stop this, so the DSL makes it a declared choice instead.

| DSL | Reach | Light-DOM output | Shadow-DOM output |
| --- | --- | --- | --- |
| `[part~="surface"] { background: ... }` | This element only (default) | Rule inside `@scope (.root) to ([data-pyro], [data-pyro-slot])` | `[part~="surface"]` rule in the shadow stylesheet |
| `propagate :color` plus the declaration in `style` | This element and everything that inherits from it | Same rule; the flag records that inheritance is intended | Same; flows into slotted content and nested components |
| `provide :surface_bg, v` | A named custom property for descendants to read | `--pyro-dropdown-surface-bg` on this element | Same; crosses shadow roots by inheritance |
| `isolate :typography` (component level) | Stops inherited text styles at this component's root | Root resets them to the component's own tokens | `:host` resets them |
| `style_scope :components` (default), `:slots` or `:none` | How far a selector in `style` reaches | The donut's `to (...)` limit | Not needed; the shadow root is the limit |

**Rules that make propagation explicit**

- Setting an inherited property on a part that contains a slot or a nested component is a compile error unless the component lists it in `propagate` (for example `propagate :color`). Otherwise the declaration must move to a part that holds no slot or nested component.
- Light-DOM slot content renders inside `<div data-pyro-slot="name" style="display: contents">`, so donuts can stop at slots. Every Pyro root carries `data-pyro`, so donuts stop at nested components.
- `provide` is the only sanctioned way to pass styling values into nested components. A nested component reads them with `var(--surface-bg, --color(neutral, base))` and falls back to its own token, so `Pyro.Components.Button` inside the dropdown can follow the surface without the dropdown reaching into it.
- Studio's `snapshot` tool reports, for each named part, which values came from a `provide` or a propagated property, so agents and reviewers can see where a value came from.

### Theme regions

Themes are custom-property blocks on a scope root, so inheritance carries them into shadow roots:

```css
@layer pyro.theme {
  @scope ([data-pyro-theme="dark"]) {
    :scope { --pyro-color-surface: oklch(0.21 0.01 260); --pyro-color-text: oklch(0.96 0 0); }
  }
}
```

Themes and modes are declared in the design module (see Design layer). Framework adapters only need an optional provider that sets `data-pyro-theme`.

### CSS DSL

Styles use one sigil, `~CSS`, written in plain CSS plus two Pyro conventions. Design values are read through functions in CSS `@function` syntax, such as `--color(primary, surface, 75%)` or `--space(3)`. Every component-private custom property starts with `--_`. Each component has exactly one `style ~CSS` block; the design module uses typed DSL values and no CSS (see Design layer). It compiles to a value IR that knows every token reference. That lets Pyro add CSS `@function` now and expand it to plain CSS; `@function` has shipped only in Chrome and Edge 139 ([MDN compat data](https://chromium.googlesource.com/external/github.com/mdn/browser-compat-data/+/HEAD/css/at-rules/function.json)).

#### One sigil, one tree

`~CSS` has no context. At compile time it parses its content into a concrete syntax tree (`%Pyro.CSS.CST{}`) and returns that tree, nothing more. It does not decide whether the content is a stylesheet or a single value, and it does not check tokens. The parser implements the CSS Syntax Level 3 specification in Elixir, with no dependencies, and reports syntax errors with the line and column inside the sigil.

Everything else happens in Spark. Transformers read the CST where it is used (table below) and lower it to the CSS IR with that context: the component's parts, variants and states. Verifiers check the result. Only the generator step (`mix pyro.gen`) prints CSS. One tree type everywhere keeps the sigil simple and lets new transformers use `~CSS` with no change to the parser.

#### Formatter

`Pyro.Formatter` is the one `Mix.Tasks.Format` plugin for all Pyro formatting. Projects add it to `plugins` in `.formatter.exs` once, and the existing `:formatter` check in ex\_check covers everything it formats. It holds no formatting rules. It collects the sigils and file extensions from its registered formatters and sends each input to the matching one.

Each kind of formatting is a separate module that implements the `Pyro.Formatter.Kind` behaviour:

- `features/0` returns the sigils and extensions the module formats, for example `[sigils: [:CSS]]`.
- `format/2` takes the source and the formatter options and returns the formatted source, or the source unchanged when it cannot parse it. With `mix format --migrate` it also applies the kind's migrations (syntax changes between Pyro major versions); without it, formatting changes only whitespace.

The first module is `Pyro.Formatter.CSS` for `~CSS`. New kinds (for example a future sigil or a generated file type) add a module and a line in the registry; `Pyro.Formatter` does not change.

The parser and the formatter share one pipeline, so there is one grammar and no second parser:

1. **Lossless parse.** The parser makes a concrete syntax tree (CST) that keeps every token, comment and blank line, with the line and column of each node. The CST can be printed back to the same source, byte for byte.
2. **Formatting.** The formatter prints the CST with fixed rules: two-space indent, one declaration per line, one blank line between rules, normalized spacing around `:`, `,` and combinators, and each comment kept with the node that follows it. With `sort_properties: true` (the default) it also puts declarations in the design order below. A test parses each formatted output again and checks that the CST is the same apart from whitespace and declaration order.
3. **Validation.** Transformers and verifiers read the same CST that the sigil returns and drop trivia (whitespace and comments) when they lower it to the CSS IR. Errors point at CST positions, so formatting and errors always agree on line and column.
4. **Partial input.** The formatter does not need the component IR. It formats a sigil that does not compile yet, and it leaves a sigil with a syntax error unchanged.

**Property order.** `sort_properties` sorts the declarations of each rule into fixed groups, in this order. In a group, properties have a fixed order from the list in `Pyro.Formatter.CSS.Order`.

1. Custom properties: `--_*`, in source order.
2. Position: `position`, `inset*`, `z-index`, `isolation`, `anchor-*`, `position-*`.
3. Layout: `display`, `container-*`, `flex*`, `grid*`, `gap`, `place-*`, `align-*`, `justify-*`, `order`.
4. Box: `box-sizing`, `inline-size` and `block-size` with their `min-` and `max-` forms, `aspect-ratio`, `margin*`, `padding*`, `overflow*`.
5. Border and shape: `border*`, `border-radius`, `outline*`.
6. Surface: `background*`, `color`, `opacity`, `box-shadow`, `filter`, `backdrop-filter`, `mask*`.
7. Typography: `font*`, `line-height`, `letter-spacing`, `text-*`, `white-space`, `word-*`.
8. Interaction: `cursor`, `pointer-events`, `user-select`, `touch-action`, `appearance`.
9. Motion: `transition*`, `animation*`, `transform*`, `translate`, `scale`, `rotate`, `will-change`.

The sort never changes the result. A shorthand always comes before its longhands, two declarations of the same property keep their order, and nested rules and at-rules stay after the declarations, in source order. A property that is not in the list is a compile error, so the list grows with what components use.

The same printer writes the CSS that `Spark.Igniter` codemods and the MCP `edit` and `scaffold` tools put into components, so generated `~CSS` is always formatted.

| Used in | Read by transformers as |
| --- | --- |
| `style ~CSS"""..."""` in `component` | A stylesheet with the expected structure below |

### Expected structure

A component's `style` has a fixed shape, and the parser checks every selector against the component's IR:

| Selector | Means | Checked against |
| --- | --- | --- |
| `:host` | The component root | Nothing |
| `:host([intent="confirm"])` | A variant value | Declared variants and their values |
| `:host([disabled])` | A reflected prop | Props with `reflect? true` |
| `:host(:state(loading))` | An internal state | Declared `state` entries |
| `[part~="base"]`, with nested `&:hover`, `&::before` | A part of the template | Parts declared in the template |
| `::slotted(...)` | Slotted content | Declared slots |
| `@media`, `@container`, `@supports`, `@starting-style` | Conditions, nested inside the forms above | Nothing |

Not allowed: type, class or ID selectors into the template (`div`, `.x`, `#y`), `!important`, and `@import`, `@layer`, `@property` or `@font-face`, which the emitters own. Every element that needs styling declares a `part`. `part :surface, exposed?: false` keeps it out of the public `::part` API.

One block serves both render modes. Shadow DOM output uses it as written. Light-DOM output rewrites it structurally, which the fixed shape makes safe:

- `:host` becomes the scope root of `@scope (.pyro-button) to ([data-pyro])`.
- `[part~="x"]` becomes `[data-part~="x"]`.
- `:state(x)` becomes `[data-state~="x"]`.
- `:host([intent="confirm"])` becomes the variant class, `.is-confirm`.

### Pyro conventions inside `~CSS`

| Form | Meaning | Checked |
| --- | --- | --- |
| `--color(primary, surface)`, `--color(primary, surface, 75%)` | Design accessor: role and step, with optional alpha | Role and step exist; the property accepts a color |
| `--space(3)`, `--radius(control)`, `--font-size(control)`, `--shadow(floating)`, `--duration(fast)` | Design accessors for each scale | Name or step exists; the type suits the property |
| `--mix(--color(primary, contrast), --color(primary, surface), 15%)` | Built-in color function | Arguments are colors and a percentage |
| `--fluid(0.5rem, 0.75rem)` | A Pyro value function, the same one the design module uses | Argument count and types |
| `--_bg`, `var(--_bg)` | A private custom property of this component | Declared in this component, on the same element or an ancestor inside it; never set from outside |
| `--pyro-button-control-block-size` | A public custom property: a styling hook for consumers | Declared in the contract with `custom_property` |

The design module generates one accessor per token group, so components never spell a token's custom property name. Each argument is a separate, typed `@function` parameter: `--color(primary, surface, 75%)` passes a role, a step and an alpha.

These rules make collisions impossible:

- Tokens and functions always have parentheses and always get the design prefix, so they cannot clash with custom properties.
- Private names always start with `--_`. A verifier fails if a component reads a `--_` name it does not declare, so a value inherited from an outer component can never leak in.
- Public names without `--_` exist only as declared component custom properties, namespaced `--<prefix>-<component>-<name>`. Component CSS never writes them; it reads them with `--default()` (see Component custom properties).
- Selectors stay real CSS. `[part~="base"]`, `:state(loading)` and `::slotted()` are checked against the component's parts and states.
- `provide` and `isolate` (see Propagation) still decide what flows to nested components.

### Component custom properties

`custom_property` declares a value of the component that apps can override at runtime and, when `themeable?`, that themes can set per theme. It has a type and the same required `description` and `guide` as every other documented entity. The component's CSS reads it explicitly with `--default(name)` or `--default(name, fallback)`. `name` is the custom property's name and `fallback` is any value of the same type. The compiler applies only the namespace rewrite: `--default(control-block-size, --size(control))` becomes `var(--pyro-button-control-block-size, var(--pyro-size-control))`. No other declaration is changed. A `var()` name cannot be computed, so `--default()` is always lowered, also in `css_functions: :native`.

```elixir
# inside `component do ... end` of Pyro.Components.Button
custom_property :control_block_size, :length do
  description "Minimum block size of the button."
  guide "Raise it for touch-first layouts; keep it equal across controls in one row."
  themeable? true
end

# in Pyro.Components.Design
theme :touch, extends: :light do
  component_property Pyro.Components.Button, :control_block_size, {2.75, :rem}
end
```

| What | Generated | Who uses it |
| --- | --- | --- |
| Public name | `--pyro-button-control-block-size` (prefix, component `name`, property) | Apps override it in their CSS; themes set it when `themeable?` |
| Read in `style`, for example on `:host` as `--_control-block-size: --default(control-block-size, --size(control))` | `--_control-block-size: var(--pyro-button-control-block-size, var(--pyro-size-control))` | The component's own CSS: `var(--_control-block-size)` |
| Theme value | `--pyro-button-control-block-size: 2.75rem` in the theme's block | All buttons inside that theme region |
| Docs and manifest | Name, type, fallback (from `--default()` in the CSS), description, guide, `themeable?` | `custom-elements.json` `cssProperties`, ExDoc, usage rules, MCP |

**Verifiers**

- Names are unique within a component. The namespace (prefix and component name) makes them unique across components and libraries.
- `description`, `guide` and a type are required. The CSS must read each custom property with `--default()` at least once, and `--default()` must name a declared custom property. The value must come from a `fallback` in every `--default()` call or from every theme; with neither, compilation fails. A fallback must have the property's type.
- A theme may set only properties declared `themeable?`, with a value of the declared type.
- Component CSS may not write a public name directly; it uses the private copy.

Calls follow the `<dashed-function>` syntax of the CSS spec exactly: every call has parentheses, even with no arguments. A bare dashed name keeps its normal CSS meaning, for example `anchor-name: --trigger` and `position-anchor: --trigger`, so Pyro never reads it as a token.

### Example

```elixir
# inside `component do ... end` of Pyro.Components.Button
custom_property :control_block_size, :length do
  description "Minimum block size of the button."
  guide "Raise it for touch-first layouts; keep it equal across controls in one row."
  themeable? true
end

style ~CSS"""
  :host {
    --_bg: --color(neutral, surface);
    --_fg: --color(neutral, contrast);
    --_border: --color(neutral, accent);
    --_hover-bg: --color(neutral, hover);
    --_control-block-size: --default(control-block-size, --size(control));
  }

  [part~="base"] {
    min-block-size: var(--_control-block-size);
    background: var(--_bg);
    color: var(--_fg);
    border: solid --border-width(control) var(--_border);
    border-radius: --radius(control);
    padding-inline: --fluid(0.5rem, 0.75rem);
    &:hover { background: var(--_hover-bg); }
  }

  :host([intent="confirm"]) {
    --_bg: --color(primary, contrast);
    --_fg: --color(primary, surface);
    --_hover-bg: --mix(--color(primary, contrast), --color(primary, surface), 15%);
  }

  :host(:state(disabled)) { color: --color(neutral, contrast, 40%); }
"""
```

With `css_functions: :expand` (the default), part of that compiles to:

```css
/* tokens.css, emitted once per theme block */
@layer pyro.tokens {
  :root, [data-pyro-theme] {
    --pyro-mix-primary-contrast-primary-surface-15: color-mix(in oklab, var(--pyro-color-primary-contrast), var(--pyro-color-primary-surface) 15%);
  }
}

/* button */
@layer pyro.components {
  :host {
    --_bg: var(--pyro-color-neutral-surface);
    --_control-block-size: var(--pyro-button-control-block-size, var(--pyro-size-control));
  }
  :host([intent="confirm"]) {
    --_hover-bg: var(--pyro-mix-primary-contrast-primary-surface-15);
  }
  [part~="base"] {
    padding-inline: clamp(0.5rem, calc(0.5rem + 2vw), 0.75rem);
    @media (width >= 80rem) { padding-inline: 0.75rem; }
  }
}
```

### From IR to compatible CSS

Every call is a node in the value IR, and the compiler picks how each one becomes CSS that works in today's browsers:

| Call | Output | Why |
| --- | --- | --- |
| Accessor (`--color(primary, surface)`, `--space(3)`) | `var(--pyro-color-primary-surface)` | A token lookup; the arguments are known at compile time |
| Derived value (`--color(..., 75%)`, `--mix(...)`) | A generated custom property in `tokens.css`, then `var()` at each use | Computed once and shared by every component that uses it |
| Computation with arguments (`--fluid(...)`) | Expanded inline, with any `@media` hoisted (`css_functions: :expand`), or a native `@function` call (`:native`) | Arguments differ per call site |

Generated custom properties are declared in every theme and mode block, not only on `:root`. A custom property computes where it is declared, so one declared only on `:root` would keep the light theme's value inside a dark `@scope` region. Generated names are derived from the call (`--pyro-mix-primary-contrast-primary-surface-15`), so the same call always shares one property. Unused generated properties are never emitted.

### Following the @function spec

The goal is to delete every transform once `@function` is widely supported, so authored `~CSS` must already be valid CSS under the current CSS Functions and Mixins draft:

1. **No Pyro dialect.** Calls use `<dashed-function>` syntax with comma-separated arguments. The only Pyro conventions are the `~CSS` sigil and the `--_` naming rule, and both are plain CSS.
2. **Real definitions.** The design module emits a real, typed `@function` for every accessor and every design function. An accessor branches on its typed parameters with `if(style(...))`:

```css
@function --color(
  --role type(neutral | primary | danger),
  --step type(base | surface | contrast | accent | hover | active),
  --alpha <percentage>: 100%
) returns <color> {
  --c: if(
    style(--role: primary) and style(--step: surface): var(--pyro-color-primary-surface);
    style(--role: primary) and style(--step: contrast): var(--pyro-color-primary-contrast);
    /* one branch per role and step, generated */
    else: var(--pyro-color-neutral-base)
  );
  result: oklab(from var(--c) l a b / var(--alpha));
}
```

3. **Lowering is only an optimization.** `css_functions: :native` emits the authored CSS unchanged, together with these definitions. `:expand` lowers each call as described above. When `@function` and `if()` are Baseline, `:native` becomes the default and the lowering code can be removed.
4. **Parity is tested in a real browser.** Chrome already implements `@function`, so Studio renders every story in both modes. It then compares screenshots and the computed styles of every named part; any difference fails the build.
5. **The spec version is pinned.** Pyro records the draft it targets in the docs and the design module output. When the draft changes, Pyro updates the parser and definitions in a major release. Authored `~CSS` is migrated by the formatter: `mix format --migrate` rewrites old syntax to the new draft.

**Expansion rules**

- Each call is inlined by substituting arguments for `var(--param)` references in the `result` value IR. Defaults fill in missing arguments.
- A `media` or `container` block inside a function is hoisted into a nested at-rule on the calling rule, repeating that declaration.
- `local` values are substituted the same way. Calls inside function bodies expand recursively, and a verifier rejects cycles.
- Arguments that are `var()` references stay as `var()`, so they still resolve at runtime where they are used.
- `css_functions: :native` emits real `@function` rules instead, for when Firefox and Safari ship them. Both modes are run through the same parity tests.

**Known differences from native `@function`.** Expansion loses runtime type checking of arguments and function-local custom properties. It also cannot express a result that depends on a style query. A verifier flags any function that uses these, and those functions are emitted as `:native` only.

**What the CSS DSL buys beyond functions**

- Token references, part names and state names in `~CSS` are verified against the design module and the component IR at compile time.
- Layer wrapping, the light-DOM donut `@scope` and SSR inlining all come from the same parsed tree.
- The Types emitter can publish each component's `::part` and custom property list for consumers' editors.

## Adapters

Each adapter is a Spark extension (for per-component overrides) plus an emitter, and generates code only from the IR. The LiveView adapter comes first because it is the hardest and the most differentiated. v1 ships only these two framework adapters plus the plain custom elements.

**Frameworks are declared once, on the library.** Every component in a library is generated for every framework the library lists. A component can opt out only with a stated reason, which the generated docs show. Partial coverage was what made Stencil-style wrapper packages unreliable.

### Native first

Every adapter compiles the whole component IR (template, `expr`, state and actions) to the framework's own component model. The custom element is the default output for vanilla use and for Studio. For an adapter, it is the last resort, and a component asks for it explicitly in that adapter's section:

```elixir
live_view do
  render :element, reason: "Form-associated control with no native input."
end
```

There is no automatic fallback. If an adapter cannot lower a feature that a component uses, compilation fails. The error names the feature and suggests a state hint or `render :element`. The reason appears in the generated docs.

**Where state lives.** LiveView and Hologram split state between client and server. A `state` entry is client-held by default. `held: :server` keeps it on the server, and `server(...)` inside `expr` marks a computation that must run on the server. Each adapter's section can also give framework-specific hints for one state entry, for example `state :open, as: :attribute` in `live_view`.

| Adapter | Client-held state | Server-held state |
| --- | --- | --- |
| LiveView | DOM attributes changed by `Phoenix.LiveView.JS` commands where the actions allow it; otherwise light-DOM bindings applied by `pyro-live.js` | A generated LiveComponent; actions become `handle_event/3` |
| Hologram | Component state; actions become Hologram actions | Hologram commands |

Native output uses the light-DOM CSS. Declarative shadow DOM on the server is therefore needed only for components with `render :element`. Studio renders every story natively for each adapter and as an element, and compares the screenshots and accessibility trees.

```elixir
defmodule Pyro.Components do
  use Pyro.Library,
    design: Pyro.Components.Design,
    frameworks: [Pyro.Frameworks.LiveView, Pyro.Frameworks.Hologram],
    components: [Pyro.Components.Button, Pyro.Components.Dropdown, Pyro.Components.TextField]
end

# in a component, only when it truly cannot support a framework:
skip_framework :hologram, reason: "Needs LiveView uploads."
```

| Adapter | Package | Generated | Main risk |
| --- | --- | --- | --- |
| LiveView | `pyro_live` (Hex) + `pyro-live.js` | Function components, JS commands, LiveComponents; elements only with `render :element` | Patching clobbers element-owned attributes |
| Hologram | `pyro_hologram` (Hex) | Hologram components with state, actions and commands | Custom events need JS interop today |

### LiveView

The adapter generates one function component per element, with `attr` and `slot` declarations taken from the IR. HEEx then checks Pyro components at compile time.

**Native output.** A component with no state renders as a function component with light-DOM CSS. Client-held state that only toggles attributes, classes or visibility lowers to `Phoenix.LiveView.JS` commands. Other client-held state uses light-DOM bindings that `pyro-live.js` applies through the bridge, with `ignoreAttributes` for the attributes it owns. Server-held state generates a LiveComponent. The markup stays native HEEx in every case. The bridge rules below also apply to these bindings.

```elixir
attr :id, :string, doc: "DOM id for the dropdown element.", required: true
attr :class, :string, default: nil
attr :rest, :global
slot :inner_block, required: true
slot :trigger, required: true

def dropdown(assigns) do
  ~H"""
  <div class={["pyro-dropdown", @class]} id={@id} data-pyro {@rest}>
    <.button popovertarget={"#{@id}-surface"} intent="action">
      <div data-pyro-slot="trigger" style="display: contents">{render_slot(@trigger)}</div>
    </.button>
    <div popover id={"#{@id}-surface"} data-part="surface">
      <div data-pyro-slot="inner_block" style="display: contents">{render_slot(@inner_block)}</div>
    </div>
  </div>
  """
end
```

With `render :element`, the output looks like this:

```elixir
attr :id, :string, required: true
attr :variant, :atom, values: [:primary, :ghost], default: :primary
attr :disabled, :boolean, default: false
attr :loading, :boolean, default: false
attr :on_press, :any, default: nil, doc: "event name or %JS{}"
attr :rest, :global
slot :inner_block
slot :icon

def button(assigns) do
  ~H"""
  <pyro-button id={@id} variant={@variant} disabled={@disabled} loading={@loading}
               data-pyro-on={Pyro.Live.encode_events(press: @on_press)} {@rest}>
    <span :for={i <- @icon} slot="icon">{render_slot(i)}</span>
    {render_slot(@inner_block)}
  </pyro-button>
  """
end
```

Rules:

- **Bridge, not per-component hooks.** `pyro-live.js` registers a bridge that the elements runtime calls from `connectedCallback`. The bridge calls LiveView's `createHook(el, ...)`, so no `phx-hook` attribute is needed. This keeps the elements package free of any `phoenix_live_view` dependency.
- **Events.** The bridge reads `data-pyro-on`. It runs `pushEvent` for an event name, or `liveSocket.execJS` for an encoded `%JS{}`, passing the event `detail` as the payload.
- **Ignored attributes.** In `mounted`, the bridge calls `this.js().ignoreAttributes(el, [...])` with the attributes the element changes itself (from `adapter_opts`). Public props stay server-owned.
- **Required `id`.** `id` is required on every component that has events, ignored attributes or form association, because hooks need a stable id.
- **Property-only props.** `attribute: false` props travel as a `data-pyro-props` JSON attribute, which the bridge applies as properties on `updated`.
- **Forms.** Form-associated components accept `field={@form[:email]}`, which sets `name`, `value` and `error` from the `Phoenix.HTML.FormField`. Native `input` and `change` events bubble from the host, so `phx-change` and `phx-submit` work unchanged.
- **Dead render.** The function component calls `Pyro.SSR` to include the declarative shadow root on the first HTTP render (see Risks for the connected-render question).

### Hologram

Hologram renders custom elements and binds native events without help. Custom events currently need JS interop, and there is an open issue to bind them automatically.

**Native output.** Hologram runs Elixir on the client, so almost every component lifts completely:

- The adapter generates a Hologram component with `prop` declarations, a `~HOLO` template and the light-DOM CSS. `expr` compiles to Elixir.
- Client-held state becomes component state, and actions become Hologram actions. Server-held state and `server(...)` become Hologram commands.
- With `render :element`, the component renders the `pyro-*` tag with props as attributes. Each declared Pyro event gets a small generated interop handler that forwards the DOM event to the component's action.

When Hologram can bind custom events itself, the generated interop code is dropped behind an adapter option. Nothing changes for component authors.

### Later adapters

Every framework adapter is a Spark extension plus an emitter that reads the IR, so React, Vue and any other framework get support by the same route. Those adapters come later, from the Pyro team or the community. To make community adapters practical, the adapter extension API, the IR structs and the emitter behaviour are public and documented, and a guide covers how to write an adapter. Generated test specs run against any adapter.

## pyro\_maniac on Pyro

In the long term, pyro\_maniac renders its Ash resource UI (views, forms, navigation) entirely through Pyro components, so every framework it supports shows the same UI. pyro\_maniac decides what to show for a resource. Pyro decides how each piece looks and behaves in each framework.

```
Pyro.Components (component DSL + design)
        │  Pyro IR
        ▼
Pyro framework adapters ──▶ pyro_components_live, pyro_components_hologram, @pyro/elements
        ▲
        │  calls Pyro components
pyro_maniac framework adapters  (render views, forms, navigation from Ash resources)
```

**What this asks of Pyro**

- **A stable, versioned component contract.** pyro\_maniac depends on component names, props, slots and events. The IR is versioned with semver, and a breaking change to a published component's contract is a major release.
- **The IR as a public API.** A pyro\_maniac adapter reads the Pyro IR to know how to call each component in its framework. It is then itself an emitter, so pyro\_maniac gains new frameworks when Pyro does, with little extra work.
- **App-level design overrides.** Apps change the look through their own design module, which extends `Pyro.Components.Design` (the screenshot's "optional Theme for Design overrides"). Neither pyro\_maniac nor the app edits component styles.
- **Components that pyro\_maniac needs.** The `Pyro.Components` backlog is driven by pyro\_maniac: data table, form field set, navigation, pagination, search and filter, kanban and attachment inputs.

Until the fold-in (Phase 3), pyro\_maniac keeps its own rendering. After it, pyro\_maniac drops its markup and styles and calls the generated Pyro components only.

## Behavior: actions and JS controllers

Behavior has two tiers: declarative `actions` for simple state changes, and a TypeScript controller for everything else. Pyro never compiles Elixir function bodies to JavaScript, so the expression set stays small enough to render identically on the server.

### Tier 1: declarative actions

```elixir
state :open, :boolean, default: false

action :toggle do
  set :open, expr(not open)
  emit :open_change, open: expr(open)
end

template do
  button do
    part :trigger
    bind :aria_expanded, expr(open)
    on :click, action(:toggle)
    slot :trigger
  end

  show expr(open) do
    div do
      part :panel
      attr :role, "region"
      slot :inner_block
    end
  end
end
```

An action can contain only `set`, `emit` and `toggle_state` (which sets the matching `CustomStateSet` entry). Anything conditional or asynchronous belongs in a controller.

### Tier 2: controllers

`component do controller "dialog.ts" end` points to a module that exports named functions. Template `call(:name)` bindings and lifecycle hooks invoke them with a typed host handle:

```ts
import type { PyroHost } from "@pyro/elements";
import type { DialogProps, DialogState } from "./generated/dialog";

export function connected(host: PyroHost<DialogProps, DialogState>) {
  host.listen(document, "keydown", (e) => e.key === "Escape" && host.action("close"));
}

export function trapFocus(host: PyroHost<DialogProps, DialogState>, event: FocusEvent) {
  // focus management via host.ref("panel")
}
```

- The `generated/` types come from the IR, so a renamed prop breaks the controller's type check.
- `PyroHost` exposes `props`, `state`, `set`, `emit`, `action`, `ref(name)`, `internals` and `listen` (auto-removed on disconnect).
- A verifier checks that every `call/1` name is exported by the controller module, by reading its export list during `mix pyro.gen`.
- Controllers use only the Pyro runtime and browser APIs. Third-party JavaScript is not allowed.

## Pyro Studio: live preview and screenshots

Pyro Studio is a dev-only app that shows the plain custom element output of every component live. It also exposes an Elixir-native screenshot API, built on the Chrome DevTools Protocol (CDP), that the MCP server hands to AI agents. Studio's UI is a LiveView app, but each preview is a bare HTML page in an iframe that loads only the generated elements and the token CSS, with no framework.

### Stories in the DSL

Stories live in the component module, so Studio, the MCP server and the generated tests all share them:

```elixir
stories do
  story :default, slots: [trigger: "Open", inner_block: "Menu items"]
  story :long_content, slots: [inner_block: {:lorem, 80}]
  matrix variant: :intent, theme: [:light, :dark], state: [:rest, :hover, :focus_visible]
end
```

`matrix` expands to one capture per combination, so a review can cover every variant, theme and interaction state.

### Live loop

1. `file_system` watches the library's `lib/` directory.
2. Studio runs `mix pyro.gen` in the library's own process (see Workspace) and receives output plus diagnostics.
3. On success, the affected story iframes reload. On failure, the last good render stays, with the diagnostics shown over it.

A document cannot redefine a custom element name, so updates reload the iframe rather than swapping modules in place. Each iframe holds a single story, so a reload is cheap.

### Screenshot API

`Pyro.Studio.Capture` is a small CDP client over `Mint.WebSocket`. It drives a pool of tabs in a headless Chrome that Studio starts with `--headless=new --remote-debugging-port`. One capture works as follows:

1. `Page.navigate` to the story URL.
2. `Emulation.setDeviceMetricsOverride` sets viewport and device pixel ratio. `Emulation.setEmulatedMedia` sets color scheme, reduced motion and forced colors.
3. `Runtime.evaluate` waits for `customElements.whenDefined`, `document.fonts.ready` and two animation frames.
4. `CSS.forcePseudoState` applies `:hover`, `:focus-visible` or `:active` to the host or a named part.
5. `DOM.getBoxModel` on the host gives the clip rectangle, padded by 16 px.
6. `Page.captureScreenshot` with that clip returns the PNG.

Each capture returns the PNG, its size, the console errors raised during render and, optionally, axe results. A text sibling, `snapshot`, returns the serialized shadow DOM plus computed styles of the named parts. It is far cheaper than an image when an agent only needs to check structure or a single CSS value.

**Visual baselines.** Accepted captures are stored under the library's `test/snapshots/`. A pixel diff with Vix produces a diff image, and a diff above the threshold fails the generated test.

**Other browsers.** CDP means Chromium only. The same capture module can later talk WebDriver BiDi, which Firefox implements, so Firefox screenshots come without a second tool.

## MCP server

Pyro Studio hosts an MCP server, so an agent can edit a component, compile it, look at it and compare it, all in one loop. It uses [Anubis MCP](https://hexdocs.pm/anubis_mcp/1.6.0/readme.md), the maintained fork of Hermes MCP. The endpoint is streamable HTTP at `/mcp` on localhost, and `mix pyro.mcp` provides stdio for clients that need it.

| Tool | Does | Returns |
| --- | --- | --- |
| `list_components` | Every component with tag, render mode and compile status | JSON |
| `get_component` | DSL source plus an IR summary: props, events, slots, parts, variants, provides | Source + JSON |
| `design_tokens` | Searches `Pyro.Design` tokens, with values per theme | JSON |
| `edit_component` | Structured edits: add prop, set option, add element, edit style, rename part | Diff + diagnostics |
| `write_component` | Replaces a component's source when a structured edit cannot express the change | Diff + diagnostics |
| `scaffold_component` | New component from a blank template or by copying an existing one | Paths |
| `validate` | Runs generation in the library process | Diagnostics with file:line |
| `screenshot` | One story × theme × state × viewport, optionally clipped to a part | PNG |
| `contact_sheet` | Every cell of a story's `matrix` in one labelled grid image | PNG |
| `snapshot` | Shadow DOM, computed styles of named parts, where each value came from | JSON |
| `compare` | Current capture against the accepted baseline | Diff PNG + changed-pixel % |
| `accept_baseline` | Stores the current capture as the baseline | Path |
| `a11y_audit` | axe on a story in each theme | Violations |
| `run_tests` | The generated specs for one component | Results |

**Editing.** `edit_component` applies changes with `Spark.Igniter` and Sourceror, so formatting and comments survive. It writes only to the component library projects (`pyro_components`, `pyro_maniac`), never to `dist/` or the tooling. Every edit can ask for `then: [:validate, :screenshot]`, so one call returns the diff, the diagnostics and a picture.

**Images are expensive, so the defaults are frugal.** `snapshot` is the cheap first check. `contact_sheet` covers a whole matrix in a single image instead of one call per cell. Screenshots default to 1× device pixel ratio and are clipped to the component.

**Resources and prompts.** Each component's `description` and `guide` text is exposed as an MCP resource, alongside the design guidelines generated from the design module. A `review_component` prompt captures the contact sheet, runs `a11y_audit` and `compare`, and asks the agent to report problems before it edits.

## Documentation and usage rules

People and AI agents both learn Pyro components from the same generated documentation, written once in the DSL. `description` is the one-line summary. `guide` is detailed guidance: when to use the component, when not to, and how it combines with others. Every published package carries both, in the formats its ecosystem reads.

### Where `guide` can appear

| Level | Example | Ends up in |
| --- | --- | --- |
| Component | `guide "Contains action menus or arbitrary content."` | Docs page, usage rules, MCP resource |
| Variant | `guide "Save, Create, Submit. The main CTA on a page or dialog."` | A "which variant" table in docs and rules |
| Prop, event, slot | `guide "Prefer the error slot for rich messages."` | Attribute docs, editor tooltips, typings |
| Design role, scale | `guide "Use for destructive actions only."` | Design guidelines page and rules |
| Library | `guide "Compose dialogs from Dialog, never Dropdown."` | Package-level overview and rules |

`guide` is Markdown. It can reference stories with `{story:dropdown/default}`, which the docs emitter replaces with Studio captures and the rules emitter with code snippets.

### Generated outputs

| Output | Built from | Audience |
| --- | --- | --- |
| ExDoc pages in each `dist/*` Hex package | description, guide, attributes, slots, variants, story captures | Elixir developers |
| `@doc` on generated LiveView and Hologram components | description, guide, `attr`/`slot` docs | Editor hover, HexDocs |
| JSDoc / TSDoc in `.d.ts` and CEM `description` fields | description, prop and event guides | TypeScript users, any editor reading the manifest |
| `usage-rules.md` (+ `usage-rules/*.md` per component) in each `dist/*` Hex package | guide text plus derived facts | Agents, via the `usage_rules` package's sync into AGENTS.md or CLAUDE.md |
| `llms.txt` and an agent skill file for npm packages | the same content as the usage rules | Agents outside Elixir |
| MCP resources | everything above, always for the current source | Agents editing Pyro itself |

**Derived facts.** Usage rules are not only the author's prose. The rules emitter adds facts that are always true because they come from the IR: required props and slots, emitted events and their payloads, form association, render mode, which variants exist and when to use each, and the tokens and roles a component consumes. Generated facts cannot go stale the way hand-written rules do.

### Verifiers

- Every documented entity requires both a `description` and a `guide`: components, variants, custom properties and libraries, and every design-module entity (palette, role, scale, theme, mode, function). Props, events and slots need at least a `doc`.
- Story references in `guide` must resolve.
- The rules emitter fails if a guide names a prop, slot or variant that does not exist (matched by the backticked identifiers in the Markdown).

Studio renders the same pages, so authors see the docs next to the live preview while they write.

## Writing standard and code quality

All Pyro prose follows ASD-STE100 Simplified Technical English (Issue 9), and every term has one meaning, defined in `documentation/glossary.md`. `ex_check` runs every quality tool, the STE check included, in each project of the workspace.

### ASD-STE100

The standard applies to:

- guides and ExDoc pages
- `@moduledoc` and `@doc`
- DSL `description`, `guide` and `doc` strings
- verifier and compiler messages
- generated usage rules

The [STE writing rules](https://en.wikipedia.org/wiki/Simplified_Technical_English) Pyro checks mechanically:

| Rule | Check |
| --- | --- |
| Procedural sentences: maximum 20 words | Sentence word count; backticked code counts as one word |
| Descriptive sentences: maximum 25 words | Same |
| One instruction per sentence | Flags two imperative verbs joined by "and" or "then" |
| Maximum six sentences per paragraph, one topic | Sentence count; lists are exempt |
| Noun clusters: maximum three words | Part-of-speech heuristic, warning only |
| Active voice, simple tenses | Flags passive and future forms, warning only |
| One word, one meaning | Glossary check (below) |

ASD owns the copyright of the STE dictionary, so Pyro does not bundle it. The checker uses the glossary plus a project list of words to avoid, each with its replacement (for example `utilize` → `use`). Authors consult the free official standard for word rulings.

### Glossary

`documentation/glossary.md` is an ExDoc extra in the Reference group and is the single source of project terms. Each entry has the term, a definition written in STE, and the synonyms not to use:

```markdown
### Framework adapter
A package that generates components for one framework from the IR.
Do not use: binding, integration, output target, wrapper package.
```

The checker parses this file:

- It flags any listed synonym in checked text.
- It flags a capitalized or backticked project term with no glossary entry.
- The docs emitter links the first use of each term on a page to its glossary entry.

First entries: component, custom element, host, part, slot, prop, event, variant, role, palette, token, scale, theme, mode, story, IR, emitter, framework adapter, render mode, propagation, design module, library. Writing the glossary also settles names that this plan still uses loosely. For example, `frameworks:` in the DSL and "adapter" in the prose become "framework" and "framework adapter".

`mix pyro.ste` ships in the `pyro` core so library authors can run it on their own `guide` text. `mix pyro.gen` runs it on DSL strings: it reports warnings locally and fails in CI. Studio's MCP server adds an `ste_review` prompt for the judgment calls a deterministic checker cannot make.

### Types

Pyro relies on the type checker built into Elixir and uses no `@spec` and no Dialyzer. Elixir v1.20 infers and gradually checks types for every program without annotations, including guards, whole function bodies, clauses and calls into dependencies ([release notes](https://elixir-lang.org/blog/2026/06/03/elixir-v1-20-0-released)).

- Every project requires Elixir `~> 1.20` (Erlang/OTP 27 or later).
- `mix compile --warnings-as-errors` makes every type violation and redundant clause a build failure.
- `@spec` is not written. A custom Credo check flags it, and Credo's spec-requiring checks are off. Dialyzer and dialyxir are not dependencies.
- Types stay visible through pattern matches, guards and structs with enforced keys, which the checker reads. The IR structs and the `Pyro.Emitter` callbacks are documented in their `@moduledoc` and `@doc`.
- When Elixir adds type signatures, Pyro adopts them; until then, nothing replaces them.

### ex\_check

Each poncho project has its own `.check.exs`. A POSIX `bin/check` script runs `mix check` in every project, and CI runs one job per project.

| Tool | Command | Projects |
| --- | --- | --- |
| `:compiler` | `mix compile --warnings-as-errors` | All |
| `:formatter` | `mix format --check-formatted` | All |
| `:spark_formatter` | `mix spark.formatter --check` | All that define DSLs |
| `:spark_cheat_sheets` | `mix spark.cheat_sheets --check` | `pyro` |
| `:credo` | `mix credo --strict` | All |
| `:ex_doc` | `mix docs --warnings-as-errors` | All published |
| `:ste` | `mix pyro.ste` | All |
| `:pyro_gen` | `mix pyro.gen --check` (fails if regenerating would change `dist/`) | `pyro_components`, `pyro_maniac` |
| `:deps_audit` | `mix deps.audit` and `mix deps.unlock --check-unused` | All |
| `:sobelow` | `mix sobelow --config` | `pyro_studio` |
| `:ex_unit` | `mix test` | All |
| `:esbuild` | `mix assets.build` in `js/` | `js/` packages |

`:pyro_gen` keeps the published `dist/` packages from drifting away from the DSL source. `:ste` and `:ex_doc` run after `:compiler`, so the docs are built only from code that compiles.

## Roadmap

Work runs in six phases, each ending at a testable gate. Phase 0 spikes the riskiest assumptions before any emitter exists. LiveView ships first because it is the hardest adapter and the one that sets Pyro apart.

&#91;embedded content: Roadmap · 6 phases, each closed by a gate\]

Phases are in dependency order, and the diagram is not to scale. Phases 4 and 5 can run in parallel once phase 3 has passed its gate.

### Phase 0 — Spikes

- [ ] Recursive `tag`, `text`, `slot`, `show` and `each` entities nest in any order, with correct error locations
- [ ] Element macros expand to `tag(...)` inside Spark sections; confirm the `Kernel.div/2` exclusion and measure compile time
- [ ] CSS `@function` expansion: argument substitution, hoisting a `media` block, nested calls
- [ ] Declarative shadow root on the dead render, then a LiveView connect: choose among the options in Risks
- [ ] Element `connectedCallback` to bridge to `createHook`; check that `ignoreAttributes` holds across patches
- [ ] Hologram: render `pyro-*` with a custom event wired through JS interop

* [ ] Rebuild the experiment's dropdown and button in the new DSL, applying the decisions in this plan
* [ ] Element-reference properties (`popoverTargetElement`, `ariaControlsElements`) across nested shadow roots in Chrome, Firefox and Safari
* [ ] CDP capture from Elixir: launch headless Chrome, capture one story clipped to its host

- [ ] Form-associated element in a LiveView form: `_unused_` tracking, focus guard during patches, `phx-debounce` on the host, reconnect recovery

* [ ] Render the dropdown and the text field in both LiveView modes (native HEEx and element); compare patch behavior, payload size, styling parity and code complexity, and record the result in the LiveView adapter section

- [ ] Native `@function` in Chrome: emit the `--color` accessor with typed parameters and `if(style(...))` on its parameters, then compare its computed values with the lowered output

### Phase 1 — DSL and IR

- [ ] `Pyro.Component` extension: `component` (with its `style` option), `props`, `state`, `events`, `actions`, `form`, `tokens`, `template`
- [ ] `Pyro.Library` extension (components, frameworks, prefix) and the new `Pyro.Design` extension (palettes, roles, themes, modes, scales, `functions`
- [ ] Transformers that derive slots and parts and build `%Pyro.IR.Component{}`
- [ ] Verifiers from the contract section, each with a failing fixture
- [ ] `Pyro.Emitter` behaviour, `mix pyro.gen`, Manifest emitter
- [ ] Button, text field and dialog written in the DSL

* [ ] Poncho workspace: `pyro` (with the design layer built in; nothing from the current `main`), `pyro_studio`, `pyro_components`, `dist/`
* [ ] `mix pyro.gen --diagnostics json` with per-file compile isolation
* [ ] `stories` section and propagation verifiers (`propagate`, `provide`, `isolate`)

- [ ] `.check.exs` per project, `bin/check`, CI matrix; `documentation/glossary.md` with the first entries; `mix pyro.ste`

* [ ] Port `PyroManiac.Dsl.Error` and `PyroManiac.Test.DslError` into `pyro` as `Pyro.Dsl.Error` and `Pyro.Test.DslError`; add `:code`, the code registry and the coverage meta-test

### Phase 2 — Elements and CSS

- [ ] Elements emitter and the hand-written Pyro runtime, including actions, `CustomStateSet` and controller loading
- [ ] CSS emitter: layers, donut `@scope` for light DOM, function expansion, constructable stylesheets
- [ ] Design emitter with contrast verification: `@property` registrations, `tokens.css` and themes out
- [ ] `ElementInternals` form association and re-dispatched `input` and `change` events
- [ ] Types emitter (`pyro.d.ts`)

* [ ] Pyro Studio: story pages, file watcher, iframe reload, diagnostics overlay
* [ ] `Pyro.Studio.Capture` CDP client, contact sheets, baselines and diffs
* [ ] MCP server: read, validate, screenshot, snapshot and compare tools first, then `edit_component`

- [ ] Docs and rules emitters: ExDoc pages with story captures, `@doc` and TSDoc, `usage-rules.md`, `llms.txt`, guide verifiers

### Phase 3 — LiveView adapter

- [ ] Function component emitter with `attr` and `slot` declarations
- [ ] `pyro-live.js` bridge: events, `%JS{}` support, ignored attributes, property-only props
- [ ] `field={@form[...]}` support for form-associated components
- [ ] Phoenix testbed with LiveViewTest and CDP specs

* [ ] Fold the pyro\_maniac repo into the poncho as `pyro_maniac`; replace its error and test helpers with the upstream `Pyro` versions

### Phase 4 — Server rendering

- [ ] SSR emitter generating `Pyro.SSR.*` modules from the IR
- [ ] Integration with the LiveView dead render
- [ ] Generated SSR parity specs

* [ ] Runtime hydration of server-rendered shadow roots from the SSR markers

### Phase 5 — Hologram adapter

- [ ] Hologram emitter: native `~HOLO` components with state, actions and commands; element wrappers with generated interop handlers only for `render :element` (drop the handlers once Hologram binds custom events natively)
- [ ] Generated event specs in the Hologram part of the Phoenix testbed

## Testing strategy

Most tests are generated from the IR, so every new component is covered in every adapter automatically. Handwritten tests are kept for the DSL itself and for cross-cutting behavior.

| Layer | What is tested | Tooling |
| --- | --- | --- |
| DSL and verifiers | Each verifier rejects a bad fixture with the right message and location | ExUnit, compile fixtures |
| IR | `Info.ir/1` for every component matches a snapshot | ExUnit snapshots |
| Emitters | Generated files match snapshots; generated TS type-checks | ExUnit, `tsc --noEmit` |
| SSR parity | Elixir SSR shadow markup equals the browser's `shadowRoot.innerHTML` after upgrade, normalized | ExUnit + CDP, per component |
| Element behavior | Props, reflection, events, `:state()`, form value and validity | ExUnit driving Studio's CDP client |
| Accessibility | axe checks for every component in light and dark themes | `axe-core injected over CDP, test-only` |
| LiveView | Generated components render under `Phoenix.LiveViewTest`; attributes survive patches; `phx-change` receives values | ExUnit + CDP on the Phoenix testbed |
| Hologram | For each IR event, firing it calls the handler; `v-model` round-trips | Generated ExUnit + CDP specs on the Phoenix testbed |

The plain custom elements are tested on Studio's story pages, and LiveView and Hologram on one Phoenix testbed app. Firefox and WebKit runs use Playwright in CI only, until the capture client speaks WebDriver BiDi. A component counts as done only when its generated specs pass in all of them.

## Risks and open questions

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Element macros clash with Kernel or Spark-generated setters | Template DSL does not compile | Phase 0 spike; drop `div/2` from the Kernel import; keep `tag` schema keys out of the HTML element names |
| Spark recursive entities across five entity types | Nesting fails or errors point to the wrong line | Phase 0 spike before any emitter work |
| Expression language creep | SSR and JS renderers diverge | Only add an expression if both renderers and a parity test land in the same change |
| Hydration mismatch between SSR and the runtime | The runtime renders again and loses focus or input | Generated SSR parity specs; on a mismatch the runtime renders cleanly and logs it in dev |
| LiveView connected render and the shadow-root template | Inert `<template>` inserted into light DOM, or patch churn | Phase 0 spike, options below |
| Reference Target not in Safari or Firefox | Labels cannot point into shadow roots | Verifier keeps label and control in one root |
| Adapter maintenance load | Material Web-style stall | Generated tests gate every adapter; drop an adapter rather than let it rot |
| Native and element output drift apart | Twice the output surface to test and document | One IR; Studio parity specs compare native and element output for every story; elements only with explicit `render :element` |
| Hand-rolled CDP client | Breaks on Chrome protocol changes | Use only stable Page, DOM, CSS, Emulation and Runtime methods; pin a Chrome for Testing version in CI |
| Propagation verifier is too strict | Authors annotate everything and stop reading warnings | Only flag inherited properties on elements that contain a slot or nested component |

**Open questions**

- [ ] LiveView connected render: emit the declarative shadow root only on the dead render, wrap it in `phx-update="ignore"`, or let the bridge strip the `<template>` on mount?
- [ ] Does each convenience macro expanding to a local `tag(...)` call resolve inside Spark's section scope in every nesting position?
- [ ] Compile-time cost of about 110 element macros imported into every component module.
- [ ] Is the shared host handle `PyroHost` enough for controllers, or do some components need class extension?
- [ ] Ship generated framework packages from a separate JS workspace, or publish npm packages straight from `mix pyro.gen` output?
