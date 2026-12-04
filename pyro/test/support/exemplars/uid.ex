defmodule Pyro.Exemplars.Uid do
  @moduledoc false
  # `uid()`: a new id for the record that an add creates, made where the
  # event fires: `crypto.randomUUID()` in Solid's handler, and in LiveView's
  # hook, which sends the event (the row's id, which the hook cannot read,
  # comes in `data-args`). An action makes one the same way.
  use Pyro.Component, design: "../design.json"

  component :ex_uid do
    description "Add buttons that name the new row."
    guide "An exemplar of `uid()`."

    prop :rows, {:list, {:map, [id: :string, label: :string]}}, default: [], doc: "The rows."

    event :add,
      detail: [id: :string, after: :string],
      doc: "The user added a row with the new `id`, after the row `after` (\"\" for the top)."

    state :added, :boolean, default: false, doc: "Whether the user added a row at the top."

    action :add_first do
      set :added, true
      emit :add, id: uid(), after: ""
    end

    template ~PYRO"""
    <div>
      <button :part="first" type="button" :on-click={add_first()}>Add at the top</button>
      <p :part="note" hidden={not added}>Added.</p>
      <ul>
        <li :for={row <- rows} :key={row.id}>
          {row.label}
          <button :part="add" type="button" :on-click={emit(:add, id: uid(), after: row.id)}>Add after</button>
        </li>
      </ul>
    </div>
    """

    stories do
      story :default do
        props rows: [%{id: "a", label: "Mash"}, %{id: "b", label: "Boil"}]
        handles [:add]
        part :first
        part :add
      end
    end
  end
end
