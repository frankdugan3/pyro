defmodule Pyro.Components.Badge do
  @moduledoc "A short label in the colors of its status, such as a state."
  use Pyro.Component, design: "design.json"

  component :badge do
    propagate [:color, :font_size, :font_weight, :line_height, :white_space]
    description "A short label in the colors of its status, such as a state."

    guide """
    Put a short text in the default slot, such as a state or a count. Set
    `variant` to a status of the design, such as `:success` or `:warning`.
    A status that signals a state (info, success, warning, danger) adds its
    icon and a hidden prefix, such as "Warning:", so the state is never
    given by the color only. Set `icon` to show another icon.
    """

    prop :icon, :icon,
      doc: "The name of an icon before the text. It replaces the icon of the status."

    slot :inner_block, doc: "The text of the badge."

    template ~PYRO"""
    <span :concept={status(variant)}>
      <Pyro.Components.Icon
        :if={icon != nil or variant_icon(:status, variant) != nil}
        :part="icon"
        name={icon || variant_icon(:status, variant)}
        size={:sm}
      />
      <span :if={variant_prefix(:status, variant) != ""} :sr-only :part="prefix">
        {variant_prefix(:status, variant) <> " "}
      </span>
      <span :part="label"><:slot /></span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      vertical-align: middle;
      max-inline-size: 100%;
      min-block-size: --size(icon_lg);
      padding-inline: --space(2);
      border-style: solid;
      border-width: --border-width(control);
      border-radius: --radius(pill);
      font-size: --font-size(caption);
      font-weight: --font-weight(medium);
      line-height: 1.25;
      white-space: nowrap;
    }

    [part~="label"] {
      overflow: hidden;
      text-overflow: ellipsis;
    }
    """

    stories do
      story :default do
        slots inner_block: "Draft"
        root tag: :span, attrs: [data_variant: "neutral"]
        no_part :icon
        no_part :prefix
        text :label, "Draft"
      end

      story :success do
        props variant: :success
        slots inner_block: "Released"
        root attrs: [data_variant: "success"]
        part :icon
        text :prefix, "Success:"
      end

      story :warning do
        props variant: :warning
        slots inner_block: "Low stock"
        text :prefix, "Warning:"
      end

      story :with_icon do
        props variant: :info, icon: "clock"
        slots inner_block: "Scheduled"
        part :icon
      end

      story :warning_german do
        locale "de"
        props variant: :warning
        slots inner_block: "Wenig Vorrat"
        text :prefix, "Warnung:"
      end
    end
  end
end
