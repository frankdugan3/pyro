defmodule Pyro.Components.Decorated do
  @moduledoc "A value in the text color of its status, with a mark, so the state is not given by color only."
  use Pyro.Component, design: "design.json"

  component :decorated do
    propagate [:color, :font_weight]

    description "A value in the text color of its status, with a mark, so the state is not given by color only."

    guide """
    Put the value in the default slot and set `variant` to a status of the
    design, such as `:success`. The value gets the text color of the status
    and a mark before it: the status's icon and a hidden prefix, such as
    "Warning:", for a state (info, success, warning, danger), or a dot for
    any other. Without `variant`, the value is plain text in the color
    around it, as in a column where only some cells have a state. Use a
    badge for a status that must stand out.
    """

    prop :variant, {:enum, [:neutral, :primary, :info, :success, :warning, :danger]},
      reflect?: true,
      doc: "The status of the value. Without it, the value is plain."

    slot :inner_block, doc: "The value."

    template ~PYRO"""
    <span>
      <span :if={variant != nil} :part="mark" :concept={mark(variant)}>
        <Pyro.Components.Icon
          :if={variant_icon(:status, variant) != nil}
          :part="icon"
          name={variant_icon(:status, variant)}
          size={:sm}
        />
        <span :else :part="dot" aria-hidden="true"></span>
        <span :if={variant_prefix(:status, variant) != ""} :sr-only :part="prefix">
          {variant_prefix(:status, variant) <> " "}
        </span>
        <span :part="value"><:slot /></span>
      </span>
      <span :else :part="value"><:slot /></span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline;
    }

    [part~="mark"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      font-weight: --font-weight(medium);
    }

    [part~="icon"] {
      color: var(--_mark-accent);
    }

    [part~="dot"] {
      flex: none;
      inline-size: --space(2);
      block-size: --space(2);
      border-radius: --radius(pill);
      background-color: var(--_mark-accent);
    }
    """

    stories do
      story :plain do
        slots inner_block: "12.5 °P"
        no_attr :data_variant
        no_part :mark
        text :value, "12.5 °P"
      end

      story :success do
        props variant: :success
        slots inner_block: "Passed"
        root attrs: [data_variant: "success"]
        part :icon
        no_part :dot
        text :prefix, "Success:"
      end

      story :danger do
        props variant: :danger
        slots inner_block: "Over limit"
        text :prefix, "Danger:"
      end

      story :custom do
        props variant: :primary
        slots inner_block: "Fermenting"
        part :dot
        no_part :prefix
      end

      story :danger_german do
        locale "de"
        props variant: :danger
        slots inner_block: "Über dem Grenzwert"
        text :prefix, "Gefahr:"
      end
    end
  end
end
