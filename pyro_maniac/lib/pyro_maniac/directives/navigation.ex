defmodule PyroManiac.Directives.Navigation do
  @moduledoc """
  `:pm-navigation` fills a shell's `nav` slot with the items of a
  navigation (`PyroManiac.Navigation`) that the actor may open, with their
  counts, and the command palette with its pages.

      :pm-navigation={MyAppWeb.Navigation}

  The value is a module with `use PyroManiac.Navigation`.

  **Where:** a component with a `nav` slot (an AppShell).

  **Example** (Brewery, `shell.ex`):

      <AppShell :pm-navigation={BreweryWeb.Navigation}>

  **Errors:** a module that is not a navigation; a component without a
  `nav` slot; a `nav` slot that the template also fills.

  **Runtime:** `navigation.tsx`, `nav_counts.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :navigation,
    on: [:component],
    group: :pages,
    runtime: ["navigation.tsx", "nav_counts.ts"],
    doc:
      "Fills a shell's `nav` slot with the items of a navigation that the actor may open: `<AppShell :pm-navigation={MyAppWeb.Navigation}>`."

  alias PyroManiac.Template.Ash.{Live, SolidLive}

  @impl true
  def check(d, node, env), do: Live.check_navigation(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidLive.lower(d, node, ctx)
end
