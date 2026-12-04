defmodule Pyro.Exemplars.SlotArgsCaller do
  @moduledoc false
  # Passing a slot with an argument: `<:item :let={i}>` names it. HEEx
  # writes it as is; Solid passes a function, `item={(i) => <>...</>}`. An
  # entry without `:let` is a function too (`() => <>...</>`).
  use Pyro.Component, design: "../design.json"

  component :ex_slot_args_caller do
    description "A caller of a slot with an argument."
    guide "An exemplar of `:let`."

    prop :marker, :string, default: "*", doc: "The text before each label."

    prop :beers, {:list, {:map, [id: :string, label: :string]}},
      default: [%{id: "a", label: "Ales"}, %{id: "s", label: "Stouts"}],
      doc: "The beers."

    template ~PYRO"""
    <div>
      <Pyro.Exemplars.SlotArgs :part="list" items={beers}>
        <:item :let={i}><strong :part="label">{marker <> " " <> i.label}</strong></:item>
        <:footer><span :part="footer">Beers</span></:footer>
      </Pyro.Exemplars.SlotArgs>
    </div>
    """

    stories do
      story :default do
        text :label, "* Ales"
        text :footer, "Beers"
      end
    end
  end
end
