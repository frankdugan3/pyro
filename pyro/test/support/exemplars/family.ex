defmodule Pyro.Exemplars.Family do
  @moduledoc false
  # A family root: its members are the `item` slot (LiveView: slot entries,
  # each a call of the member; Solid: the children, inside the family's
  # context). It provides `selected` and receives the members' `select`.
  # Its reflected `orientation` styles the members (`:parent(...)`), and
  # roving over the members clicks the one that gets the focus.
  use Pyro.Component, design: "../design.json"

  component :ex_family do
    description "A family root."
    guide "An exemplar of a family root."

    prop :label, :string, required?: true, doc: "The accessible name of the list."
    prop :selected, :string, doc: "The value of the selected item."

    prop :orientation, {:enum, [:horizontal, :vertical]},
      default: :horizontal,
      reflect?: true,
      doc: "The direction of the items."

    event :select, detail: [id: :string], doc: "The user chose an item."

    roving :items do
      items :item
      click_on_focus true
    end

    family do
      member Pyro.Exemplars.FamilyItem, as: :item
      provide :selected, selected
    end

    template ~PYRO"""
    <div role="tablist" aria-label={label}>
      <:slot name="item" />
    </div>
    """

    stories do
      story :default do
        props label: "Views", selected: "b"
        handles [:select]

        slots item: [
                {Pyro.Exemplars.FamilyItem, [value: "a"], [inner_block: "A"]},
                {Pyro.Exemplars.FamilyItem, [value: "b"], [inner_block: "B"]}
              ]

        root attrs: [role: "tablist", aria_label: "Views"]
        renders Pyro.Exemplars.FamilyItem
      end
    end
  end
end
