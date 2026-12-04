# Glossary

Each project term has one meaning. Use the term as written here. Do not use
the listed synonyms. The `mix pyro.ste` check reads this file.

### Component
A reusable unit of UI that one Pyro DSL module describes.
Do not use: widget, control element.

### Root
The one element at the top of a component's template. It gets the root
class (`pyro-button`) and the caller's `class`. A component whose root is
one native element forwards the native attributes to it.
Do not use: wrapper element.

### Part
A named element of a template (`:part="label"`). Styles select it, and
`id_of(:label)` names its id.
Do not use: subelement.

### Slot
A place in a template where content from outside the component goes. The
default slot is `:inner_block`.
Do not use: outlet slot, placeholder.

### Prop
A public input of a component.
Do not use: parameter, argument, input property.

### Event
A notice that a component sends to its caller. Every output uses its DSL
name (`close`, `on_close`, `onClose`). A native event is an event of the
root element, which the caller binds itself.
Do not use: callback.

### Optional event
An event that turns a feature on: the template tests it with
`handled?(:retry)`, so the Retry button shows only when someone handles
`retry`. A story lists the events that it pretends to handle
(`handles [:retry]`). It replaces flag props such as `retryable`.
Do not use: flag, capability prop.

### State
A value that a component owns, such as whether a section is open. An
action changes it. Solid keeps it in a signal, LiveView in the
component's hook.
Do not use: local data, internal prop.

### Action
The `set` and `emit` steps that an event of the template runs
(`:on-click={toggle()}`).
Do not use: reducer.

### Variant
One value of a named axis that changes how a component looks, such as `intent`.
Do not use: flavor, modifier.

### Role
A semantic color group in a design, such as `primary`.
Do not use: color group.

### Palette
A raw set of colors that only the design reads.
Do not use: swatch set.

### Token
A named design value that the tokens emitter writes as a CSS custom property.
Do not use: design variable.

### Scale
A group of typed design values, such as spacing or radii.
Do not use: ramp.

### Theme
A set of role colors and values that applies to a region of the page.
Do not use: skin.

### Mode
A runtime setting that changes design values, such as density.
Do not use: preference set.

### Story
One configuration of a component for previews and tests.
Do not use: example, demo, fixture.

### Expectation
A check of a story or of an edge case (`conformance`): a part, an
attribute, a text or a nested component that the output must have.
Pyro generates a test of it for every target.
Do not use: assertion.

### Behavior
Steps on a story that a browser runs in every target: focus, click,
press a key, then check the focus, the attributes and the events.
Do not use: interaction test, scenario.

### IR
The intermediate representation: the plain structs that every emitter reads.
Do not use: AST, model, schema.

### Emitter
A module that turns the IR into files.
Do not use: generator, writer, output target.

### Framework adapter
A module that generates components for one framework from the IR, with
its emitters.
Do not use: binding, integration, output target, wrapper package.

### Expr
The subset of Elixir that templates use, typed at compile time. Each form
lowers to plain Elixir and plain TypeScript that give the same value.
Do not use: expression language, DSL code.

### Helper
A named pure function that a template calls, with a body in a subset of
Elixir. The LiveView module gets the body as written; the Solid package
gets its TypeScript translation. Its examples are tests in both targets.
Do not use: util, extension function.

### Fragment
A named piece of a template that renders where `<.name />` names it,
with its own arguments.
Do not use: partial, snippet, include.

### Controller
A TypeScript module for DOM behavior that the template cannot express:
focus, keys, measuring, timers, drag. The template binds its functions
(`controller(:keydown)`). Solid imports it; LiveView runs it in the
component's hook.
Do not use: script, behavior file.

### Hook
The colocated LiveView hook of a component. It runs the actions, the
controller, roving focus and the events that read the element's value.
Do not use: client program.

### Propagation
The flow of inherited styles into slots and nested components.
Do not use: style leaking, bleeding.

### Design file
The JSON file (`design.json`) that owns every design value. `Pyro.Design`
reads it; Pyro Studio's design page edits it.
Do not use: theme file, design module.

### Library
A module that uses `Pyro.Library` and lists the components to generate.
Do not use: component set, kit.

### Concept
A named part of the design structure, such as `control`, that styles a
part (`:concept={control(variant, intent, size)}`).
Do not use: mixin, recipe.

### Concept size
One size of a concept, such as `sm`, which sets its block size, inline padding and font size.
Do not use: scale, density.

### Literal concept option
A fixed variant, intent or size of a concept on a part, such as `:concept={control(:ghost)}`. It adds no prop.
Do not use: preset.

### Icon
A named outline path in the `icons` section of the design. A prop of type `:icon` takes its name.
Do not use: glyph, symbol.

### Message
A string of a component, in its `messages` section, as MessageFormat 2.
`msg/2` reads it in the locale; the PO files of the library translate it.
Do not use: label prop, translation key.

### Family
A root component and the members that go in its slots, such as `tabs`
and `tab`. The root lists them with `member`. Items are members, not a
data prop, so they can hold any markup and come from a loop over a
LiveView stream.
Do not use: compound component, sub-component.

### Provided value
A value that a family root gives its members (`provide`), and that a
member reads as a prop (`from_parent`). Solid puts it in the family's
context; LiveView passes it to each member.
Do not use: inherited prop, context prop.

### Locale table
The CLDR data of one locale that the format functions read: names and
patterns of dates, plural rules. `mix pyro.gen` generates it.
Do not use: locale data, Intl.

## Names

Proper names that are not project terms. `mix pyro.ste` warns about a
capitalized word in a sentence that is neither a term nor a name here.

- Pyro
- Pyro Studio
- Studio
- Brewery
- Solid
- LiveView
- LiveComponent
- Phoenix
- Mix
- Elixir
- Erlang
- Spark
- Ash
- Gettext
- JavaScript
- TypeScript
- Chromium
- Chrome
- Firefox
- Safari
- Playwright
- Node
- Hex
- WCAG
- STE
- ASD-STE100
- CLDR
- MessageFormat
- MutationObserver
- IANA
