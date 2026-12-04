defmodule Pyro.Exemplars.Collection do
  @moduledoc false
  # Collections: lists of records. `rows` may be a LiveView stream (not
  # `whole`): HEEx renders its `:for` from `collection_entries(@rows)`,
  # each item with the stream's DOM id, in a parent with an id and
  # `phx-update="stream"` when it is one; the attr takes a list or a stream.
  # `tags` is `whole`, a plain list read in full (its count). Both are
  # keyed `<For>`s in Solid. The item slot `row` gets each row, with the
  # caller's own fields.
  use Pyro.Component, design: "../design.json"

  component :ex_collection do
    description "Collections."
    guide "An exemplar of `collection`: a streamable one with an item slot, and a whole one."

    prop :label, :string, default: "Rows", doc: "The accessible name of the list."

    collection :rows do
      doc "The rows, in order."
      key :id
      shape id: :string, label: :string
      item_slot :row
      item_doc "The markup of a row. It gets the row."
    end

    collection :tags do
      doc "The tags, all of them."
      shape id: :string, name: :string
      open false
      whole true
    end

    template ~PYRO"""
    <div>
      <ul :part="rows" aria-label={label}>
        <li :for={row <- rows} :key={row.id} :part="row" data-id={row.id}>
          <:slot name="row" arg={row}>{row.label}</:slot>
        </li>
      </ul>
      <p :part="tags" data-count={Enum.count(tags)}>
        <span :for={tag <- tags} :key={tag.id} :part="tag">{tag.name}</span>
      </p>
    </div>
    """

    stories do
      story :default do
        props rows: [%{id: "b1", label: "B-041"}, %{id: "b2", label: "B-042"}],
              tags: [%{id: "ipa", name: "IPA"}]

        part :row
        text :row, "B-041"
        text :tag, "IPA"
      end

      story :slotted do
        props rows: [%{id: "b1", label: "B-041", style: "IPA"}]
        slots row: [{:arg, :label}, " · ", {:arg, :style}]
        text :row, "B-041 · IPA"
      end

      story :empty do
        no_part :row
        no_part :tag
      end
    end
  end
end
