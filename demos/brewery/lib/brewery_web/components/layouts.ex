defmodule BreweryWeb.Layouts do
  @moduledoc """
  The layouts of the server pages: the root of the LiveView pages (the sign
  in, the register, and the reset of a password). The rest of the interface
  is the Solid app (`BreweryWeb.PageController.app/2`).
  """
  use BreweryWeb, :html

  embed_templates "layouts/*"

  @doc """
  The boot script of Pyro's Preferences, inline in `<head>` (from
  `dist/live`): it applies the stored theme, density, and contrast before
  the page renders, so a dark theme does not flash light. Both root
  layouts render it.
  """
  defdelegate preferences_boot(assigns), to: Pyro.Components.Live.PreferencesBoot
end
