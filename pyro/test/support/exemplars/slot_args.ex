defmodule Pyro.Exemplars.SlotArgs do
  @moduledoc false
  # A slot with an argument: `slot :item, arg: @item` and `<:slot
  # name="item" arg={item}>`. HEEx renders `render_slot(@item, item)`;
  # Solid's prop is a function of the item, `item?: (item: ...) =>
  # JSX.Element`, called as `p.item ? untrack(() => p.item?.(item())) :
  # <>fallback</>`: an object goes untracked, as a fragment's args, so a
  # change of the item updates the slot's elements in place (a link in it
  # keeps its focus); a value that is not an object, as the footer's
  # count, goes tracked (`p.footer?.(p.items.length)`). The item is an
  # open map: a caller's item may have more fields, which the slot gets;
  # Solid's component is generic over it (`T extends ExSlotArgsItem`).
  use Pyro.Component, design: "../design.json"

  @item {:map, [id: :string, label: :string], open: true}

  component :ex_slot_args do
    description "A list with an item slot."
    guide "An exemplar of a slot with an argument."

    prop :items, {:list, @item}, default: [], doc: "The items."
    slot :item, arg: @item, doc: "An item's line. It gets the item; the label without it."
    slot :footer, arg: :integer, doc: "Below the list. It gets the count."

    template ~PYRO"""
    <div>
      <ul>
        <li :for={item <- items} :key={item.id} :part="item">
          <:slot name="item" arg={item}>{item.label}</:slot>
        </li>
      </ul>
      <:slot name="footer" arg={Enum.count(items)} />
    </div>
    """

    stories do
      story :default do
        props items: [%{id: "a", label: "Ales"}, %{id: "l", label: "Lagers"}]
        text :item, "Ales"
      end

      # `{:arg, :label}` reads the slot's argument, as a prop or as text;
      # `{:arg, []}` is the argument itself.
      story :filled do
        props items: [%{id: "a", label: "Ales", style: "Pale"}]

        slots item: [
                {Pyro.Exemplars.Attributes, label: {:arg, :label}},
                " (",
                {:arg, :style},
                ")"
              ],
              footer: ["Count: ", {:arg, []}]

        text :item, "Ales (Pale)"
      end
    end
  end
end
