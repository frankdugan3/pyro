defmodule Pyro.Exemplars.Keyed do
  @moduledoc false
  # Keyed lists: `:key={g.id}` on a `:for` over a list. HEEx writes it as
  # is; Solid writes `<For keyed={(g) => g.id}>`, and the loop variable is
  # then an accessor (`g().label`). An index comes from
  # `Enum.with_index/1`: HEEx as is, Solid's second argument (`i()`). A
  # capture inside the loop names its parameter apart from the loop's
  # `item` (`(x) => x.id === item().id`); an optional ARIA boolean from
  # `if c, do: v` is `c && to_string(v)` in HEEx.
  use Pyro.Component, design: "../design.json"

  @group {:map,
          [id: :string, label: :string, items: {:list, {:map, [id: :string, label: :string]}}]}

  component :ex_keyed do
    description "Keyed lists."
    guide "An exemplar of `:key` and `Enum.with_index/1` in a `:for`."

    prop :groups, {:list, @group}, default: [], doc: "The groups, with their items."

    fragment :entry,
             ~PYRO"""
             <li :part="entry" data-id={entry.id}>{entry.label}</li>
             """,
             args: [entry: {:map, [id: :string, label: :string]}]

    template ~PYRO"""
    <div>
      <section
        :for={{g, i} <- Enum.with_index(groups)}
        :key={g.id}
        :part="group"
        data-index={i}
        aria-expanded={if i == 0, do: not Enum.empty?(g.items), else: nil}
      >
        <Pyro.Exemplars.Attributes
          :for={item <- g.items}
          :key={item.id}
          label={g.label <> ": " <> item.label}
          pressed={Enum.any?(g.items, &(&1.id == item.id))}
        />
        <ul>
          <.entry :for={item <- g.items} :key={item.id} entry={item} />
        </ul>
      </section>
    </div>
    """

    stories do
      story :default do
        props groups: [
                %{
                  id: "a",
                  label: "Ales",
                  items: [%{id: "p", label: "Pale"}, %{id: "s", label: "Stout"}]
                },
                %{id: "l", label: "Lagers", items: [%{id: "h", label: "Helles"}]}
              ]

        part :group
        part :entry
        text :entry, "Pale"
      end

      story :empty do
        no_part :group
      end
    end
  end
end
