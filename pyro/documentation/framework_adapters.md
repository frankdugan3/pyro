# Writing a framework adapter

A framework adapter generates components for one framework from the IR.
Pyro has two. `Pyro.Frameworks.LiveView`, in `pyro`, writes Phoenix
function components. `Pyro.Frameworks.Solid`, in the `pyro_solid`
package, writes Solid 2 components. Read the Solid adapter to see an
adapter in its own package. This guide shows the parts of an adapter,
with a small adapter for a framework called `Acme`.

## From the DSL to the files

1. A component module uses `Pyro.Component` (`Pyro.Component.Dsl`). At
   compile time, `Pyro.Template` parses its `~PYRO` template and
   `Pyro.Template.Types` gives each expression a type.
2. The final transformer (`Pyro.Component.Transformers.BuildIR`) checks the
   component and builds one `%Pyro.IR.Component{}`. Every check fails at
   compile time with a `Pyro.Dsl.Error` that names a fix.
3. A library module uses `Pyro.Library` and lists the components and the
   adapters. `Pyro.Library.Info.ir/1` builds the `%Pyro.IR.Library{}`.
4. `mix pyro.gen` runs the core emitters (`Pyro.Emitter.core/0`: tokens,
   CSS, icons, stories and docs), then the emitters of each adapter. It
   checks the TypeScript files with `tsc` and writes only the files that
   changed (`Pyro.Gen`).

```elixir
use Pyro.Library,
  design: "design.json",
  frameworks: [Pyro.Frameworks.LiveView, Pyro.Frameworks.Acme],
  components: [MyApp.Components.Button]
```

Every target renders light DOM and uses the one stylesheet of `css/`
(`Pyro.Emitter.Tokens`, `Pyro.Emitter.CSS` and `Pyro.Emitter.Icons`).
An adapter writes markup with the root class and the `data-part`
attributes; it writes no CSS.

## The framework module

```elixir
defmodule Pyro.Frameworks.Acme do
  @behaviour Pyro.Framework

  @impl true
  def name, do: :acme

  @impl true
  def emitters, do: [Pyro.Emitter.Acme]

  @impl true
  def check(library) do
    for %Pyro.IR.Component{controller: %{}} = c <- library.components do
      [
        code: :acme_controller,
        registry: Pyro.Frameworks.Acme.Errors,
        module: c.module,
        path: [:component, :controller],
        location: Pyro.Dsl.Error.section_location(c.module, [:component]),
        why: "the Acme adapter cannot run a controller.",
        fix: "remove the controller, or give Acme a way to run it."
      ]
    end
  end
end
```

`check/1` returns one keyword list for each problem, in the form of
`Pyro.Dsl.Error.build/1`. An adapter defines its error codes in its own
registry (`Pyro.Dsl.Error.Registry`). `Pyro.Library.Info.check/1` runs the
checks, and `mix pyro.gen` stops when one returns a problem.

A framework module can also define `npm_packages/0`, the pinned packages
that `tsc` needs to check its output. `mix pyro.gen` fetches them with
`Pyro.NPM`. The Solid adapter lists `solid-js` and `@solidjs/web` there.

## Native first

Generate the component in the framework itself: its markup, its state and
its events, as a good developer of that framework writes them by hand.
Pyro has no fallback and no runtime package. When the adapter cannot
lower a feature, `check/1` reports it at compile time, with a fix.

The two adapters show the idea:

* LiveView: `attr` and `slot` declarations, plain Elixir in every
  expression, and the caller's `phx-*` attributes for native events. A
  component gets a colocated hook (`Pyro.Emitter.LiveView.Hook`) only
  when it needs one: for state, a controller, roving focus, a modal or
  `target_value()`.
* Solid: props come through `merge` and are never destructured. The
  template uses `<Show>` and `<For>`, each state is a signal, the
  component imports its controller, and every expression is plain
  TypeScript.

## The emitters

An emitter is pure. It reads a `%Pyro.IR.Library{}` and returns the files
as `{path, contents}` pairs. Paths are relative to the output directory,
such as `dist/`.

```elixir
defmodule Pyro.Emitter.Acme do
  @behaviour Pyro.Emitter

  @impl true
  def emit(library, _opts) do
    for component <- library.components do
      {"acme/#{component.name}.ex", module(component)}
    end
  end

  defp module(component), do: "# The Acme component #{component.name}\n"
end
```

Put the output of the adapter in its own directory, such as `acme/`.
Write a package there, with its own `mix.exs` or `package.json`, so an
application depends on it like any other package. The LiveView adapter
writes `live/`, a Mix project; the Solid adapter writes `solid/`, an npm
package of `.tsx` sources.

Write JavaScript packages as TypeScript, with a `tsconfig.json` from
`Pyro.Gen.TypeScript.tsconfig/2`. `mix pyro.gen` checks them with `tsc`
(`Pyro.Gen.TypeScript`).

## The IR

Read only the IR. Never read Spark state in an emitter. The IR is a public
API with a major version (`Pyro.IR.version/0`). The main fields of
`%Pyro.IR.Component{}`:

| Field | What it holds |
| --- | --- |
| `props`, `events`, `slots` | The API of the component, with typed props and event details. |
| `template`, `fragments` | The `~PYRO` nodes (`Pyro.Template`), with a typed tree in each `Pyro.Template.Expr`. |
| `root_class`, `root_tags`, `native_root` | The root: its class, its possible tags, and whether it forwards the native attributes. |
| `parts`, `concepts`, `style` | The parts, the design concepts on them and the component's CSS. |
| `states`, `actions` | The values that the component owns and the steps that change them. |
| `helpers`, `messages` | The pure functions of the template and the strings of the UI. |
| `controller` | The TypeScript module of the component, its exports and the props it reads. |
| `family`, `member_of` | A family root and its members, or the root of a member. |
| `roving`, `modal`, `reorder`, `motion` | Generated TypeScript for focus, dialogs, reordering and motion. |
| `stories`, `expectations`, `behaviors` | What each target must render and do. |

### Expressions

`Pyro.Template.Types` types each expression once, and each target lowers
the typed tree: `Pyro.Template.Lower.elixir/2` for Elixir and
`Pyro.Template.Lower.ts/2` for TypeScript. Expr has no form whose Elixir
and JavaScript results could differ (see the expressions cheat sheet).
So a new adapter that lowers each typed node gives the same values as
the others.

### State, actions and controllers

A state has a type and a default. An action is a list of `{:set, state,
typed}` and `{:emit, event, detail}` steps. Solid keeps each state in a
signal and runs the steps in the event handler. LiveView renders the
first paint from the defaults, and its hook keeps the state, runs the
steps and sets the attributes that read the state. The hook reads what
the caller gave for an event from the root's `data-on-<event>`
attribute. It pushes an event name (to `phx-target` when the root has
one), and it runs a `%JS{}`.

A controller is a TypeScript module beside the component's source. The
template binds its functions (`:on-keydown={controller(:keydown)}`). Each
function gets the bound element and the event. When the controller names
`props:` or `emits:`, it also gets a context with those props and an
`emit` function. An exported `update(root)` runs after the first paint and after
each change of those props.

### Families

A family root lists its members (`member Pyro.Components.Tab, as: :tab`)
and the values that it gives them (`provide`). A member reads them as
props (`from_parent`). LiveView callers write the members as slot
entries, and the root passes each value to each member. Solid callers
write the member components as children, and the root puts the values in
a Solid context.

## Tests

Test the adapter at three levels:

* Exemplars: `pyro/test/support/exemplars/` has one small component for
  each lowering feature. Snapshot the output of each one
  (`PYRO_SNAPSHOTS=update` rewrites the snapshots after a review), and
  render its stories.
* Generated tests: the LiveView emitter writes a test for each component
  to `live/test`, which renders every story and expectation with
  `Phoenix.LiveViewTest`. `pyro_solid` renders the exemplars with the
  development build of Solid.
* Browser tests: Pyro Studio renders each story in every target in
  Chromium, compares the trees, and runs the behaviors.
