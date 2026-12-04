defmodule Pyro.Components.MenuSeparator do
  @moduledoc "A line between the items of a menu."
  use Pyro.Component, design: "design.json"

  component :menu_separator do
    description "A line between the items of a menu."

    guide """
    Put a menu separator between two runs of related items in a menu, such
    as before Delete. The arrow keys pass over it. Use a menu group instead
    when the run has a name.
    """

    template ~PYRO"""
    <div role="separator"></div>
    """

    style ~CSS"""
    :host {
      block-size: --border-width(control);
      margin-block: --space(1);
      margin-inline: calc(-1 * --space(1));
      background-color: --color(neutral, muted);
    }
    """
  end
end
