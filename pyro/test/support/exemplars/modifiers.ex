defmodule Pyro.Exemplars.Modifiers do
  @moduledoc false
  # The modifiers of an emit: `debounce` sends the search after a pause in
  # the typing, `throttle` Refresh at most once a second, and
  # `then_focus` moves the focus once the caller's new props render: Raise
  # keeps it on the raised item's button (by its `data-key`), Remove sends
  # it to the search.
  use Pyro.Component, design: "../design.json"

  component :ex_modifiers do
    description "A searchable list."
    guide "An exemplar of `debounce`, `throttle` and `then_focus`."

    prop :items, {:list, {:map, [id: :string, label: :string]}}, default: [], doc: "The items."

    event :search, detail: [text: :string], doc: "The user typed."
    event :raise, detail: [id: :string], doc: "The user raised an item."
    event :remove, detail: [id: :string], doc: "The user removed an item."
    event :refresh, doc: "The user asked for the list again."

    template ~PYRO"""
    <div>
      <input
        :part="search"
        type="search"
        aria-label="Search"
        :on-input={emit(:search, text: target_value()) |> debounce(200)}
      />
      <button :part="refresh" type="button" :on-click={emit(:refresh) |> throttle(1000)}>Refresh</button>
      <ul :part="list">
        <li :for={item <- items} :key={item.id} :part="item">
          {item.label}
          <button
            :part="raise"
            type="button"
            data-key={item.id}
            :on-click={emit(:raise, id: item.id) |> then_focus(:raise, item.id)}
          >Raise</button>
          <button
            :part="remove"
            type="button"
            :on-click={emit(:remove, id: item.id) |> then_focus(:search)}
          >Remove</button>
        </li>
      </ul>
    </div>
    """

    stories do
      story :default do
        props items: [%{id: "a", label: "Ale"}, %{id: "b", label: "Bock"}]
        handles [:search, :raise, :remove, :refresh]
        part :search
        part :raise
      end
    end
  end
end
