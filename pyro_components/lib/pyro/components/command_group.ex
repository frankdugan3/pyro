defmodule Pyro.Components.CommandGroup do
  @moduledoc "A group of the results of a command palette, with its label."
  use Pyro.Component, design: "design.json"

  component :command_group do
    composite? true
    propagate [:color, :font_size, :font_weight, :letter_spacing, :text_transform]
    description "A group of the results of a command palette, with its label."

    guide """
    Put groups in the default slot of a command palette, and the command
    items of each group in its default slot. Set `label` to the name of the
    group, such as "Pages". Leave out a group without results.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The name of the group. It shows above the results and names the group."

    slot :inner_block, required?: true, doc: "The items of the group, in order."

    template ~PYRO"""
    <div role="group" aria-label={label}>
      <div :part="label" aria-hidden="true">{label}</div>
      <:slot />
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      margin-block-end: --space(2);
    }

    [part~="label"] {
      padding-block: --space(2) --space(1);
      padding-inline: --space(3);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.06em;
      text-transform: uppercase;
    }
    """
  end
end
