# Pyro.Solid

The Solid 2 adapter of Pyro. It compiles each Pyro component to a native
Solid component: light-DOM markup with the structure of the custom element,
Solid signals for the state, and callback props for the events. The light
stylesheet of the library (`css/components.css`) styles it.

```elixir
use Pyro.Library,
  design: "design.json",
  frameworks: [Pyro.Frameworks.Solid],
  components: [...]
```

`mix pyro.gen` writes `solid/`, an npm package of TypeScript sources. The
application compiles them with its Solid compiler (`@solidjs/vite-plugin`);
`mix pyro.gen` checks them with `tsc`. See `Pyro.Frameworks.Solid` for the
mapping of props, events, slots and controllers.

A family of components (a tab list and its tabs) shares one Solid context.
The root of the family exports it as `<Root>Context` (`TabsContext`). A
component that gives context wraps the content of its slots in it; a member
reads its props with `context?: true` from it, and has the prop's default
outside a family. Those props are not in its `ComponentProps`: no caller
sets them.

## Tests

```sh
mix test
```

The tests emit the fixture components of `pyro` (`../pyro/test/support`)
and check the package with `tsc`. They also render the output under
Solid's development build, in Node with happy-dom, and run a scenario
against it (`test/fixtures/render`): the behaviors of the DSL, the
optional events, the scope and the families. The JSX is compiled with Solid's compiler.
`Pyro.NPM` fetches every package, and node comes from mise.

`mix check` runs the compiler with `--warnings-as-errors`, the formatter,
`mix credo --strict`, the docs and the tests.
