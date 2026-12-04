defmodule Pyro.Exemplars.KeepFocus do
  @moduledoc false
  # `keep_focus`: when the caller removes the item whose Remove button had
  # the focus, the Remove button of the item that took its place takes it
  # (the next one, else the one before), else the Add button. `announce`
  # makes the count a polite status and the error an assertive alert.
  use Pyro.Component, design: "../design.json"

  component :ex_keep_focus do
    composite? true
    description "Kept focus in a list whose items the caller removes."
    guide "An exemplar of `keep_focus`."

    prop :items, {:list, :string}, default: [], doc: "The items."
    event :remove, detail: [id: :string], doc: "The user removed an item."
    event :add, doc: "The user pressed Add."

    keep_focus :list do
      focus :remove
      fallback :add
    end

    # `announce`: LiveRegion's attributes on a part.
    announce :count
    announce :error, politeness: :assertive

    template ~PYRO"""
    <div>
      <ul :part="list">
        <li :for={i <- items} :key={i} data-value={i}>
          {i}
          <button type="button" :part="remove" :on-click={emit(:remove, id: i)}>Remove</button>
        </li>
      </ul>
      <button type="button" :part="add" :on-click={emit(:add)}>Add</button>
      <p :part="count" :sr-only>{Enum.count(items)} items</p>
      <p :if={Enum.empty?(items)} :part="error">No items</p>
    </div>
    """

    stories do
      story :default do
        props items: ["a", "b", "c"]
        handles [:remove, :add]
        part :list
        part :count
      end
    end
  end
end
