defmodule Pyro.Exemplars.FamilyItem do
  @moduledoc false
  # A family member: `selected` comes from the root (an attr that the root
  # passes in LiveView, the context in Solid), and `select` goes to it.
  # `:parent(...)` styles a part by the root's reflected attribute.
  use Pyro.Component, design: "../design.json"

  component :ex_family_item do
    description "A family member."
    guide "An exemplar of a family member."
    member_of Pyro.Exemplars.Family

    prop :value, :string, required?: true, doc: "The value of the item."
    slot :inner_block, required?: true, doc: "The text of the item."
    from_parent :selected, {:optional, :string}, doc: "The value of the selected item."

    event :select,
      detail: [id: :string],
      from_parent?: true,
      doc: "The user chose the item."

    template ~PYRO"""
    <button
      type="button"
      role="tab"
      aria-selected={selected == value}
      :on-click={emit(:select, id: value)}
    >
      <span :part="label"><:slot /></span>
    </button>
    """

    style ~CSS"""
    :parent([data-orientation="vertical"]) [part~="label"] {
      display: block;
    }
    """
  end
end
