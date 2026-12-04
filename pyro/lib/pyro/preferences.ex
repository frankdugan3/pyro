defmodule Pyro.Preferences do
  @moduledoc """
  The boot script of the user preferences of a design (the theme and each
  mode, `Pyro.IR.Design.preferences/1`).

  A component that reads `preferences()` lets the user choose them; each
  choice is an attribute on `<html>`, saved in `localStorage` under the
  attribute's name, and the default value removes it. The boot script sets
  the saved values before the first paint, so the page does not flash:
  LiveView's `<.preferences_boot />` in the root layout's `<head>`, Solid's
  `preferencesBoot()` before the first render.

  The boot script also writes the user's choice of language and time zone
  (or the browser's languages and zone) into cookies, which LiveView's
  `<Lib>.Live.Locale` reads for the first render of the next visit
  (`Pyro.Locale.boot_js/0`).
  """

  alias Pyro.IR

  @doc "The library's preferences when a component reads `preferences()`, else nil."
  def used(%IR.Library{} = lib) do
    Enum.find_value(lib.components, fn c ->
      case Pyro.Template.Lower.find({c.template, c.fragments}, :preferences) do
        {:preferences, _, list} -> list
        nil -> nil
      end
    end)
  end

  @doc """
  The statements of the boot script, the same in both targets: for each
  preference, a saved value that is one of its values and not its default
  is set on `<html>`. LiveView wraps them in a function that it calls,
  Solid makes them the body of `preferencesBoot()`.
  """
  def boot_js(preferences) do
    rows =
      Enum.map_join(preferences, ",\n", fn p ->
        values = Enum.map_join(p.values, ", ", &Jason.encode!/1)

        "  { attribute: #{Jason.encode!(p.attribute)}, values: [#{values}], fallback: #{Jason.encode!(p.default)} }"
      end)

    """
    const preferences = [
    #{rows}
    ];
    for (const { attribute, values, fallback } of preferences) {
      let value = null;
      try {
        value = localStorage.getItem(attribute);
      } catch {}
      if (value && value !== fallback && values.includes(value)) {
        document.documentElement.setAttribute(attribute, value);
      }
    }
    #{Pyro.Locale.boot_js()}\
    """
  end
end
