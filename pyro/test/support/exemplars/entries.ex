defmodule Pyro.Exemplars.Entries do
  @moduledoc false
  # A slot with entries: `slot :col, arg: @row, entry: [id: :string, ...]`,
  # filled as Phoenix's table is (`<:col :let={row} id="name"
  # label="Name">{row.name}</:col>`). The template reads the entries as a
  # list (`:for={c <- col}`, `c.label`) and renders one with `<:slot
  # name="col" entry={c} arg={row}>`. HEEx declares the slot's attributes
  # (`slot :col do attr :id ... end`) and renders `render_slot(c, row)`;
  # Solid takes `col?: { id: string; ...; children?: (col: T) =>
  # JSX.Element }[]`, read as `(p.col ?? [])`, and calls `c().children`.
  use Pyro.Component, design: "../design.json"

  @row {:map, [id: :string], open: true}

  component :ex_entries do
    description "A table with columns as slot entries."
    guide "An exemplar of a slot with entries."

    prop :rows, {:list, @row}, default: [], doc: "The rows."

    slot :col,
      arg: @row,
      entry: [id: :string, label: :string, numeric: {:optional, :boolean}],
      texts: [:label],
      doc: "A column: its header is `label`, its cells the content, which gets the row."

    template ~PYRO"""
    <table>
      <thead>
        <tr>
          <th :for={c <- col} :key={c.id} :part="header" scope="col">{c.label}</th>
        </tr>
      </thead>
      <tbody>
        <tr :for={row <- rows} :key={row.id} :part="row">
          <td :for={c <- col} :key={c.id} :part="cell" data-numeric={c.numeric == true and ""}>
            <:slot name="col" entry={c} arg={row}>-</:slot>
          </td>
        </tr>
      </tbody>
    </table>
    """

    stories do
      story :default do
        props rows: [
                %{id: "a", name: "Ales", count: "12"},
                %{id: "l", name: "Lagers", count: "4"}
              ]

        slots col: [
                {[id: "name", label: "Name"], [{:arg, :name}]},
                {[id: "count", label: "Count", numeric: true], [{:arg, :count}]}
              ]

        text :header, "Name"
        text :cell, "Ales"
      end
    end
  end
end
