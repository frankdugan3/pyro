defmodule Pyro.Exemplars.MapHelpers do
  @moduledoc false
  # Helpers over maps of known fields: a helper takes and gives lists of
  # maps (`{:list, {:map, [...]}}`), with `Enum.map/2`, `Enum.filter/2`,
  # `Enum.reduce/3`, field access and map literals. LiveView gets it as
  # written; Solid's TypeScript builds object literals. Open maps stay out.
  use Pyro.Component, design: "../design.json"

  @event {:map, [id: :string, day: :string, title: :string]}
  @cell {:map, [day: :string, titles: {:list, :string}, count: :integer]}

  component :ex_map_helpers do
    description "Map helpers."
    guide "An exemplar of helpers over maps."

    prop :days, {:list, :string}, default: [], doc: "The days, ISO dates."
    prop :events, {:list, @event}, default: [], doc: "The events, each on a day."

    helper :cells do
      arg :days, {:list, :string}
      arg :events, {:list, @event}
      returns {:list, @cell}
      doc "One cell per day, with the titles of its events."

      examples [
        {[["2026-11-12", "2026-11-13"], [%{id: "a", day: "2026-11-12", title: "Mash"}]],
         [
           %{day: "2026-11-12", titles: ["Mash"], count: 1},
           %{day: "2026-11-13", titles: [], count: 0}
         ]}
      ]

      body do: Enum.map(days, fn day -> cell(day, events) end)
    end

    helper :cell do
      arg :day, :string
      arg :events, {:list, @event}
      returns @cell
      private? true

      body do
        %{
          day: day,
          titles: Enum.map(Enum.filter(events, fn e -> e.day == day end), fn e -> e.title end),
          count: Enum.count(Enum.filter(events, fn e -> e.day == day end))
        }
      end
    end

    template ~PYRO"""
    <ul>
      <li :for={c <- cells(days, events)} :key={c.day} :part="cell">
        {c.day <> ": " <> Integer.to_string(c.count)}
      </li>
    </ul>
    """

    stories do
      story :default do
        props days: ["2026-11-12"], events: [%{id: "a", day: "2026-11-12", title: "Mash"}]
        text :cell, "2026-11-12: 1"
      end
    end
  end
end
