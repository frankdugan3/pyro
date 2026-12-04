defmodule Pyro.Exemplars.SlotOnly do
  @moduledoc false
  # A component whose content is a slot, and an integer in text (`+{more}`).
  use Pyro.Component, design: "../design.json"

  component :ex_slot_only do
    description "Slot only."
    guide "An exemplar of a component whose content is its default slot."

    prop :label, :string, required?: true, doc: "The accessible name."
    prop :more, :integer, doc: "How many are not shown."
    slot :inner_block, doc: "The content."

    template ~PYRO"""
    <span role="img" aria-label={label}>
      <:slot />
      <span :if={more != nil and more > 0} :part="more" aria-hidden="true">+{more}</span>
    </span>
    """

    style ~CSS"""
    :host > * {
      position: relative;
    }

    :host > * + * {
      margin-inline-start: --space(1);
    }

    :host > *:hover {
      z-index: 1;
    }
    """

    stories do
      story :default do
        props label: "Ana, Ben"
        slots inner_block: [{Pyro.Exemplars.Leaf, text: "A"}, {Pyro.Exemplars.Leaf, text: "B"}]
        root tag: :span, attrs: [role: "img", aria_label: "Ana, Ben"]
        no_part :more
      end

      story :more do
        props label: "Ana, Ben and 3 more", more: 3
        slots inner_block: [{Pyro.Exemplars.Leaf, text: "A"}]
        text :more, "+3"
      end
    end

    conformance do
      expect "no mark for zero" do
        given label: "Nobody", more: 0
        no_part :more
      end
    end
  end
end
