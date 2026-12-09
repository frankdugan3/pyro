defmodule PyroManiac.Directives.PaletteToggle do
  @moduledoc """
  `:pm-palette-toggle` makes a button open and close the command palette
  of a navigation, as its hotkey does, and shows the button only once the
  palette is there.

      :pm-palette-toggle={MyAppWeb.Navigation}

  The value is the module of the navigation that `:pm-navigation` fills.

  **Where:** a button component (an IconButton, a Button).

  **Example** (Brewery, `shell.ex`):

      <IconButton icon="command" label="Command palette" size={:sm} tip
        :pm-palette-toggle={BreweryWeb.Navigation} />

  **Errors:** a module that is not a navigation; a component without a
  click event.

  **Runtime:** `navigation.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"palette-toggle",
    on: [:component],
    group: :pages,
    runtime: ["navigation.tsx"],
    doc:
      "Makes a button open and close the command palette of a navigation, as its hotkey does: `<IconButton icon=\"command\" label=\"Command palette\" tip :pm-palette-toggle={MyAppWeb.Navigation} />`."

  alias PyroManiac.Template.Ash.{Live, SolidLive}

  @impl true
  def check(d, node, env), do: Live.check_palette(d, node, env)

  @impl true
  def solid(d, node, ctx), do: SolidLive.lower(d, node, ctx)
end
