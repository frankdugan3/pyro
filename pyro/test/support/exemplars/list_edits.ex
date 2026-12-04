defmodule Pyro.Exemplars.ListEdits do
  @moduledoc false
  # Emits that compute the caller's new list in the template, then move the
  # focus (`then_focus`): a select in a loop whose detail reads its value
  # and the loop variable (LiveView's hook gets the item's key from
  # `data-args`), a button that changes a field of one item (a map literal
  # joined with the item), and one that appends an item (`++`).
  use Pyro.Component, design: "../design.json"

  @item {:map, [key: :string, direction: {:enum, [:asc, :desc]}]}

  component :ex_list_edits do
    composite? true
    description "A list that the caller owns, edited in place."
    guide "An exemplar of list edits in the template."

    prop :value, {:list, @item}, default: [], doc: "The items."
    event :change, detail: [value: {:list, @item}], doc: "The new items."

    template ~PYRO"""
    <div>
      <ul>
        <li :for={item <- value} :key={item.key}>
          <select
            :part="key"
            data-key={item.key}
            :on-change={emit(:change,
              value:
                Enum.map(value, fn v ->
                  if v.key == item.key, do: %{key: target_value(), direction: v.direction}, else: v
                end)
            )
            |> then_focus(:key, item.key)}
          >
            <option value={item.key} selected>{item.key}</option>
            <option value="other">other</option>
          </select>
          <button
            :part="flip"
            type="button"
            data-key={item.key}
            :on-click={emit(:change,
              value:
                Enum.map(value, fn v ->
                  if v.key == item.key, do: %{key: v.key, direction: :desc}, else: v
                end)
            )
            |> then_focus(:flip, item.key)}
          >Descending</button>
        </li>
      </ul>
      <button
        :part="add"
        type="button"
        :on-click={emit(:change, value: value ++ [%{key: "new", direction: :asc}])
        |> then_focus(:key, "new")}
      >Add</button>
    </div>
    """

    stories do
      story :default do
        props value: [%{key: "a", direction: :asc}]
        handles change: {:value, :value}
        part :flip
      end
    end
  end
end
