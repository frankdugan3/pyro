defmodule Pyro.Exemplars.Rovings do
  @moduledoc false
  # `roving` with a tab stop and a layout: a grid of days whose arrows past
  # the edge send `date_change` (the days' `data-date` moved by the arrow),
  # lanes of cards that Enter or a click activates, the cells of a grid
  # with Page Up and Page Down, and a tree whose Right and Left send
  # `toggle`, with typeahead. The generated module keeps one tab stop in
  # each after every render.
  use Pyro.Component, design: "../design.json"

  component :ex_rovings do
    composite? true
    description "Rovings with layouts."
    guide "An exemplar of `roving` with a tab stop and layouts."

    prop :days, {:list, :string}, default: [], doc: "The days of the grid (ISO)."
    prop :date, :string, doc: "The current day."

    prop :lanes, {:list, {:map, [id: :string, cards: {:list, :string}]}},
      default: [],
      doc: "The lanes."

    prop :rows, {:list, {:map, [id: :string, cells: {:list, :string}]}},
      default: [],
      doc: "The rows."

    prop :nodes, {:list, {:map, [id: :string, label: :string, open: :boolean]}},
      default: [],
      doc: "The tree."

    event :date_change, detail: [date: :string], doc: "An arrow went past the days."
    event :activate, detail: [id: :string], doc: "The user opened a card or a row."

    event :toggle,
      detail: [id: :string, expanded: :boolean],
      doc: "The user opened or closed a node."

    roving :days do
      on :days
      items :day
      tab_stop true
      layout {:grid, 7}
      past_edge :date_change
    end

    roving :cards do
      on :lanes
      items :card
      tab_stop true
      layout :lanes
      activate :activate
    end

    roving :cells do
      on :grid
      items :cell
      tab_stop true
      layout :cells
      page 10
      activate :activate
    end

    roving :nodes do
      on :tree
      items :node
      tab_stop true
      layout :tree
      typeahead true
      expand :toggle
    end

    template ~PYRO"""
    <div>
      <div :part="days" role="grid" aria-label="Days">
        <button
          :for={d <- days}
          :key={d}
          :part="day"
          type="button"
          data-date={d}
          data-current={d == date and ""}
        >{d}</button>
      </div>
      <div :part="lanes">
        <section :for={l <- lanes} :key={l.id} :part="lane" data-id={l.id}>
          <div :part="cards">
            <article :for={c <- l.cards} :key={c} :part="card" data-id={c} tabindex="-1">{c}</article>
          </div>
        </section>
      </div>
      <table :part="grid" role="grid">
        <tbody>
          <tr :for={r <- rows} :key={r.id} data-id={r.id}>
            <td :for={c <- r.cells} :key={c} :part="cell" role="gridcell">{c}</td>
          </tr>
        </tbody>
      </table>
      <ul :part="tree" role="tree" aria-label="Nodes">
        <li
          :for={n <- nodes}
          :key={n.id}
          :part="node"
          role="treeitem"
          data-id={n.id}
          aria-expanded={n.open}
          tabindex="-1"
        >
          {n.label}
        </li>
      </ul>
    </div>
    """

    stories do
      story :default do
        props days: ["2026-11-02", "2026-11-03"],
              date: "2026-11-03",
              lanes: [%{id: "todo", cards: ["a", "b"]}],
              rows: [%{id: "r1", cells: ["x", "y"]}],
              nodes: [%{id: "n1", label: "One", open: false}]

        handles [:date_change, :activate, :toggle]
        part :day
        part :card
      end
    end
  end
end
