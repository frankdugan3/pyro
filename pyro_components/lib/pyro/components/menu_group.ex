defmodule Pyro.Components.MenuGroup do
  @moduledoc "A named group of the items of a menu."
  use Pyro.Component, design: "design.json"

  component :menu_group do
    propagate [:color, :font_size]
    description "A named group of the items of a menu."

    guide """
    Put a menu group around a run of related items in a menu, such as the
    radio items of one choice ("Sort by"). Set `label` to its name: it
    shows above the items, and assistive technology reads it as the name of
    the group. The arrow keys move through the groups as through one list.
    """

    prop :label, :string, text?: true, required?: true, doc: "The name of the group."

    slot :inner_block, required?: true, doc: "The menu items of the group."

    template ~PYRO"""
    <div role="group" aria-label={label}>
      <div :part="label" aria-hidden="true">{label}</div>
      <:slot />
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
    }

    :host(:not(:first-child)) {
      margin-block-start: --space(1);
      padding-block-start: --space(1);
      border-block-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="label"] {
      padding-block: --space(1);
      padding-inline: --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
    }
    """
  end
end
