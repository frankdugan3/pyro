defmodule Pyro.Exemplars.TableRows do
  @moduledoc false
  # A table whose rows are a `:for` over a fragment, and a select whose
  # options are a `:for`: the content of `table`, `tbody`, `tr` and
  # `select` has no text, so no whitespace goes between their children
  # (Solid's compiler rejects text in a `<tbody>`, which the browser would
  # move out of the table; HTML drops it, so LiveView renders the same).
  use Pyro.Component, design: "../design.json"

  component :ex_table_rows do
    description "A table of rows."
    guide "An exemplar of whitespace in a table."

    prop :rows,
         {:list, {:map, [id: :string, name: :string]}},
         default: [],
         doc: "The rows."

    fragment :row,
             ~PYRO"""
             <tr :part="row" data-id={row.id}>
               <td :part="name">{row.name}</td>
               <td>{row.id}</td>
             </tr>
             """,
             args: [row: {:map, [id: :string, name: :string]}]

    template ~PYRO"""
    <div>
      <table>
        <thead>
          <tr>
            <th>Name</th>
            <th>Id</th>
          </tr>
        </thead>
        <tbody>
          <.row :for={r <- rows} row={r} />
          <tr :if={Enum.empty?(rows)} :part="empty">
            <td colspan="2">None</td>
          </tr>
        </tbody>
      </table>
      <select :part="pick">
        <option :for={r <- rows} value={r.id}>{r.name}</option>
        <.options />
      </select>
    </div>
    """

    fragment :options, ~PYRO"""
    <option value="">None</option>
    """

    stories do
      story :default do
        props rows: [%{id: "a", name: "Ales"}, %{id: "b", name: "Lagers"}]
        part :row
        text :name, "Ales"
        no_part :empty
      end

      story :empty do
        no_part :row
        text :empty, "None"
      end
    end
  end
end
