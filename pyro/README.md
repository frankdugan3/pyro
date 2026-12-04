# Pyro

Pyro describes each component once, in Spark DSL modules. Emitters generate
the output for each target from one intermediate representation (IR).

The core output is a library of standard custom elements with design tokens.
Framework adapters generate LiveView components from the same IR.

## Parts of Pyro

- `Pyro.Component` defines a component: its props, events, state, actions,
  form behavior, template and `~CSS` style.
- `Pyro.Design` reads a design file (`design.json`, edited in Pyro Studio):
  the color ladder, roles, themes, modes, scales, intents and concepts. Pyro
  checks contrast when the components compile.
- `Pyro.Library` lists the components and the design of a library.
- `mix pyro.gen` runs the emitters and writes the output.

## Generate a library

Set the library in the project config:

```elixir
def project do
  [pyro: [library: MyApp.Components, out: "dist"], ...]
end
```

Then run the task:

```sh
mix pyro.gen
```

The output goes to `dist/npm`. It has one ES module for each element and the
Pyro runtime, each with its `.d.ts` types and its TypeScript source in
`src/`. It also has `custom-elements.json`, the stories for Pyro Studio and
the usage rules. `mix pyro.gen` writes the TypeScript, checks it with the
native `tsc` and builds the JavaScript with esbuild. `Pyro.Tools` fetches
both from npm on first use, with no Node.

## Strings, formats and the scope

A component declares its strings in a `messages` section, in
MessageFormat 2, and reads them with `msg/2`. `format_date/2` and the
other `format_*` functions use the CLDR table of a locale. The library
names its locales:

```elixir
use Pyro.Library, design: "design.json", components: [...]
locales ["en", "de"]
default_locale "en"
```

`mix pyro.messages.extract` writes `priv/gettext/pyro.pot` and a PO file
for each other locale. Translators fill in each `msgstr`, in MessageFormat 2.
`mix pyro.gen` checks every translation. A missing one falls back to the
default locale, with a warning. Then it compiles the tables and the
messages into the outputs, so no CLDR library or `Intl` runs in the app.
The CLDR data comes from [localize](https://hex.pm/packages/localize):
run `mix localize.download_locales de`, or set `config :localize,
allow_runtime_locale_download: true`.

At run time, the components read the app's scope, `%{locale:,
time_zone:}`. LiveView gives it in the `scope` attr, Solid in
`<ScopeProvider>`. A custom element reads the nearest `lang` and
`data-pyro-time-zone`. An instance overrides the scope with its `locale`
and `time_zone` props, and its strings with the `messages` prop. An app
overrides the strings of the library with its own PO files and `mix
pyro.messages.compile`. For times in other zones, the server needs a time
zone database: `config :elixir, :time_zone_database, Tz.TimeZoneDatabase`.

## Create a component

```sh
mix pyro.gen.component MyApp.Components.Card --description "A box for related content."
```

The task writes a component that compiles and passes every check, and adds
it to the library. Use `--from MyApp.Components.Button` to start from a copy
of an existing component. `mix pyro.remove.component MyApp.Components.Card`
removes a component again, unless another component nests it. Both tasks
need `igniter` in the project.

## Formatting

Add the formatter plugin to `.formatter.exs`. It formats `~CSS` sigils and
sorts declarations into a fixed order.

```elixir
[plugins: [Pyro.Formatter], import_deps: [:pyro]]
```
