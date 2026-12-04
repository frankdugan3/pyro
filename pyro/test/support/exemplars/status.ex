defmodule Pyro.Exemplars.Status do
  @moduledoc false
  # A concept whose variants name their roles (`status` in the design),
  # with an icon and a hidden prefix per variant (`variant_icon/2`,
  # `variant_prefix/2`), an exposed step and a control part that takes the
  # status's colors.
  use Pyro.Component, design: "../design.json"

  component :ex_status do
    description "A status."
    guide "An exemplar of a concept with role variants."

    slot :inner_block, doc: "The text."

    template ~PYRO"""
    <span :concept={status(variant)}>
      <Pyro.Exemplars.Icons
        :if={variant_icon(:status, variant) != nil}
        :part="icon"
        name={variant_icon(:status, variant)}
      />
      <span :if={variant_prefix(:status, variant) != ""} :sr-only :part="prefix">
        {variant_prefix(:status, variant) <> " "}
      </span>
      <span :part="label"><:slot /></span>
      <button type="button" :part="close" :concept={control(:ghost)} aria-label="Close">x</button>
    </span>
    """

    style ~CSS"""
    :host {
      border-inline-start: solid --border-width(control) var(--_status-accent);
    }

    [part~="close"] {
      --_control-contrast: var(--_status-contrast);
    }
    """

    stories do
      story :default do
        slots inner_block: "Draft"
        root attrs: [data_variant: "neutral"]
        no_part :icon
        no_part :prefix
        text :label, "Draft"
      end

      story :danger do
        props variant: :danger
        slots inner_block: "Failed"
        root attrs: [data_variant: "danger"]
        part :icon
        text :prefix, "Danger:"
      end
    end
  end
end
