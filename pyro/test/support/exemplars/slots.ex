defmodule Pyro.Exemplars.Slots do
  @moduledoc false
  # The default slot, a named slot with a fallback, `slotted?`, and a text
  # prop that wins over the default slot. The default slot has no fallback:
  # LiveView passes it whenever the call has a body.
  use Pyro.Component, design: "../design.json"

  component :ex_slots do
    description "The slots."
    guide "An exemplar of slots and fallbacks."

    prop :label, :string, doc: "The text, when the default slot is empty."

    slot :inner_block, doc: "The text."
    slot :aside, doc: "Content beside the text."
    slot :footer, doc: "A footer."

    template ~PYRO"""
    <div>
      <span :if={label != nil} :part="label">{label}</span>
      <span :else :part="label"><:slot /></span>
      <span :part="aside"><:slot name="aside"><em>none</em></:slot></span>
      <footer :if={slotted?(:footer)} :part="footer"><:slot name="footer" /></footer>
    </div>
    """

    stories do
      story :fallbacks do
        props label: "Text"
        text :label, "Text"
        text :aside, "none"
        no_part :footer
      end

      story :filled do
        slots inner_block: "Slot", aside: "Aside", footer: "Foot"
        text :label, "Slot"
        text :aside, "Aside"
        text :footer, "Foot"
      end

      story :named_only do
        props label: "Text"
        slots aside: "Aside"
        text :label, "Text"
        text :aside, "Aside"
      end
    end
  end
end
