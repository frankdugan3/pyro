defmodule Pyro.Frameworks.LiveView do
  @moduledoc """
  The Phoenix LiveView adapter.

      use Pyro.Library,
        design: "design.json",
        frameworks: [Pyro.Frameworks.LiveView],
        components: [...]

  `mix pyro.gen` writes `live/`, a Mix project with one function
  component for each component (`Pyro.Emitter.LiveView`), written as a
  LiveView developer would write it: `attr` and `slot` declarations, the
  root as the main element with the root class, the caller's `class` and
  the global attributes (`phx-click`, `aria-*`, `data-*`), reflected props
  as `data-*` attributes, and plain Elixir in every expression. Native
  events are the caller's `phx-*` bindings. A link root is `<.link>`, so
  it takes `navigate` and `patch`.

  The project also holds the conformance tests of the stories and
  expectations, which render each one with `Phoenix.LiveViewTest` and
  check the DOM with LazyHTML.
  """

  @behaviour Pyro.Framework

  alias Pyro.IR.Names

  @impl true
  def name, do: :live_view

  @impl true
  def emitters, do: [Pyro.Emitter.LiveView]

  @impl true
  def check(_library), do: []

  @doc "The module of a component's function component, such as `Pyro.Components.Live.Button`."
  def module(lib, component), do: Module.concat([lib.module, Live, Names.pascal(component.name)])
end
