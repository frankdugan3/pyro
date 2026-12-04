defmodule Pyro.Frameworks.Solid do
  @moduledoc """
  The Solid 2 adapter.

      use Pyro.Library,
        design: "design.json",
        frameworks: [Pyro.Frameworks.Solid],
        components: [...]

  `mix pyro.gen` writes `solid/`, an npm package with one Solid 2 component
  for each component (`Pyro.Emitter.Solid`). The package ships its
  TypeScript sources: the application compiles their JSX with the Solid
  compiler (`@solidjs/vite-plugin`), as it compiles its own. `mix pyro.gen`
  checks them with `tsc`.

  Each component is written as a Solid 2 developer writes it, with 2.0's
  own APIs:

    * Props are read, never destructured. Defaults come from `merge`, and a
      missing prop is `undefined`.
    * A component whose root is one native element forwards the native
      attributes to it with `omit`, typed with `ComponentProps<"tag">`, so
      the caller passes `onClick`, `ref`, `aria-*` and the rest with type
      checking. A `composite?` component takes its declared props plus
      `class`.
    * The default slot is `children`; a named slot is a prop that takes
      JSX. A slot with a fallback is `<Show when={...} fallback={...}>`.
    * Conditions are `<Show>`, with narrowing function children where a
      value must be set. Classes are the array form.
    * Expressions are plain TypeScript, with no helper module, and the ARIA
      booleans are written as the strings that the attribute types demand.
  """

  @behaviour Pyro.Framework

  alias Pyro.Emitter.Solid.App

  @impl true
  def name, do: :solid

  @impl true
  def emitters, do: [Pyro.Emitter.Solid]

  @impl true
  def check(_library), do: []

  @doc """
  The files of an app's components (`Pyro.App`): for each one a `.tsx`
  and the `.css` that it imports (`Pyro.Emitter.Solid.App`).
  """
  @impl true
  def app_files(app, components), do: App.files(app, components)

  @doc "The npm packages that `tsc` needs to check the Solid package."
  def npm_packages do
    [
      {"solid-js", "2.0.3"},
      {"@solidjs/web", "2.0.3"},
      {"@solidjs/signals", "2.0.3"},
      {"seroval", "1.8.2"},
      {"seroval-plugins", "1.8.0"},
      {"csstype", "3.2.3"}
    ]
  end
end
