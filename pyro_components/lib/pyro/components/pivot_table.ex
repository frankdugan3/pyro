defmodule Pyro.Components.PivotTable do
  @moduledoc "A pivot table: a measure by the values of two fields, in rows and columns, with totals."
  use Pyro.Component, design: "design.json"

  @header {:map, [id: :string, label: :string, href: {:optional, :string}]}
  @total {:map, [id: :string, value: {:optional, :float}]}
  @cell {:map,
         [row: :string, column: :string, value: {:optional, :float}, href: {:optional, :string}]}

  component :pivot_table do
    description "A pivot table: a measure by the values of two fields, in rows and columns, with totals."

    guide """
    Use a pivot table to compare a number across two groupings at once, such
    as the volume of the batches by brewer and by stage. `row_headers` and
    `column_headers` are the groups, in order, and each item of `cells` is
    the value of one row and one column; a cell without a value is empty.
    `row_totals` add a Total column, `column_totals` a Total row, and
    `total` the corner where they meet. Values are formatted in the locale,
    with `unit` after them. A header or a cell with `href` is a link, such
    as to the list behind it. `row_label` heads the column of the row
    headers. With `loading`, a placeholder shows; with no rows or no
    columns, a note.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the table, its caption."

    prop :row_label, :string,
      text?: true,
      doc: "The header of the column of the row headers, such as `Brewer`."

    prop :row_headers, {:list, @header}, default: [], doc: "The rows, in order."
    prop :column_headers, {:list, @header}, default: [], doc: "The columns, in order."
    prop :cells, {:list, @cell}, default: [], doc: "The values, by row and column."

    prop :row_totals, {:list, @total},
      default: [],
      doc: "The total of each row, by its id: a Total column."

    prop :column_totals, {:list, @total},
      default: [],
      doc: "The total of each column, by its id: a Total row."

    prop :total, :float, doc: "The total of every value, where the totals meet."
    prop :unit, :string, doc: "The unit after each value, such as `L`."

    prop :loading, :boolean,
      default: false,
      doc: "When true, a placeholder shows instead of the table."

    measure :cells

    messages do
      message :total, "Total", doc: "The header of the totals of the rows and of the columns."
      message :empty, "No data", doc: "The note of a table without rows or columns."
    end

    helper :cell_value do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns {:optional, :float}
      doc "The value of a row and a column, or nil."

      examples [
        {[[%{row: "ana", column: "brewing", value: 1200.0}], "ana", "brewing"], 1200},
        {[[%{row: "ana", column: "brewing", value: 1200.0}], "ana", "packaging"], nil}
      ]

      body do
        (Enum.find(cells, fn c -> c.row == row and c.column == column end) ||
           %{row: row, column: column, value: nil}).value
      end
    end

    helper :cell_of do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns {:optional, @cell}
      doc "The cell of a row and a column, or nil."

      examples [
        {[[%{row: "ana", column: "brewing", value: 1200.0}], "ana", "brewing"],
         %{row: "ana", column: "brewing", value: 1200.0}},
        {[[%{row: "ana", column: "brewing", value: 1200.0}], "ana", "packaging"], nil}
      ]

      body do
        Enum.find(cells, fn c -> c.row == row and c.column == column end)
      end
    end

    helper :total_value do
      arg :totals, {:list, @total}
      arg :id, :string
      returns {:optional, :float}
      doc "The total of a row or a column, or nil."

      examples [
        {[[%{id: "ana", value: 2000.0}], "ana"], 2000},
        {[[%{id: "ana", value: 2000.0}], "bo"], nil}
      ]

      body do
        (Enum.find(totals, fn t -> t.id == id end) || %{id: id, value: nil}).value
      end
    end

    fragment :number,
             ~PYRO"""
             <span :if={n != nil}>
               {if unit != nil, do: format(n, :number) <> " " <> unit, else: format(n, :number)}
             </span>
             """,
             args: [n: {:optional, :float}]

    fragment :cell,
             ~PYRO"""
             <a
               :if={c != nil and c.value != nil and c.value != 0 and c.href != nil}
               :part="cell_link"
               href={c.href}
             >
               <.number n={c.value} />
             </a>
             <span :if={c != nil and c.value == 0} :part="zero"><.number n={c.value} /></span>
             <.number :if={c != nil and c.value != nil and c.value != 0 and c.href == nil} n={c.value} />
             """,
             args: [c: {:optional, @cell}]

    template ~PYRO"""
    <div aria-busy={loading}>
      <Pyro.Components.Skeleton :if={loading} :part="loading" shape={:table} rows={4} />
      <p
        :if={not loading and (Enum.empty?(row_headers) or Enum.empty?(column_headers))}
        :part="empty"
      >
        {msg(:empty)}
      </p>
      <div
        :if={not loading and not Enum.empty?(row_headers) and not Enum.empty?(column_headers)}
        :part="scroll"
      >
        <table :part="table">
          <caption :part="caption">{label}</caption>
          <thead>
            <tr :part="head_row">
              <th :if={row_label != nil} :part="corner" scope="col">{row_label}</th>
              <td :else :part="corner"></td>
              <th
                :for={c <- column_headers}
                :key={c.id}
                :part="column_header"
                scope="col"
                title={c.label}
              >
                <a :if={c.href != nil} :part="column_link" href={c.href}>{c.label}</a>
                <span :else :part="column_label">{c.label}</span>
              </th>
              <th :if={not Enum.empty?(row_totals)} :part="total_header" scope="col">
                {msg(:total)}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={r <- row_headers} :key={r.id} :part="row" data-id={r.id}>
              <th :part="row_header" scope="row">
                <a :if={r.href != nil} :part="row_link" href={r.href}>{r.label}</a>
                <span :else>{r.label}</span>
              </th>
              <td :for={c <- column_headers} :key={c.id} :part="cell" data-column={c.id}>
                <.cell c={cell_of(cells, r.id, c.id)} />
              </td>
              <td :if={not Enum.empty?(row_totals)} :part="row_total">
                <.number n={total_value(row_totals, r.id)} />
              </td>
            </tr>
          </tbody>
          <tfoot :if={not Enum.empty?(column_totals)}>
            <tr :part="total_row">
              <th :part="total_label" scope="row">{msg(:total)}</th>
              <td :for={c <- column_headers} :key={c.id} :part="column_total" data-column={c.id}>
                <.number n={total_value(column_totals, c.id)} />
              </td>
              <td :if={not Enum.empty?(row_totals)} :part="grand_total">
                <.number n={total} />
              </td>
            </tr>
          </tfoot>
        </table>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="scroll"] {
      overflow: auto;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    [part~="table"] {
      inline-size: 100%;
      border-collapse: separate;
      border-spacing: 0;
      font-size: --font-size(control);
      font-variant-numeric: tabular-nums;
    }

    [part~="caption"] {
      position: absolute;
      inline-size: 1px;
      block-size: 1px;
      margin: -1px;
      padding: 0;
      overflow: hidden;
      border: 0;
      clip-path: inset(50%);
      white-space: nowrap;
    }

    [part~="corner"], [part~="column-header"], [part~="total-header"] {
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, accent);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.04em;
      text-align: end;
      text-transform: uppercase;
      white-space: nowrap;
    }

    [part~="corner"] {
      text-align: start;
    }

    [part~="row-header"], [part~="total-label"] {
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast);
      font-weight: --font-weight(medium);
      text-align: start;
      white-space: nowrap;
    }

    [part~="column-link"], [part~="row-link"], [part~="cell-link"] {
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.2em;

      &:focus-visible {
        border-radius: --radius(small);
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="cell"], [part~="row-total"], [part~="column-total"], [part~="grand-total"] {
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast);
      text-align: end;
      white-space: nowrap;
    }

    [part~="zero"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="row-total"], [part~="total-header"], [part~="grand-total"] {
      border-inline-start: solid --border-width(control) --color(neutral, accent);
      font-weight: --font-weight(strong);
    }

    [part~="total-label"], [part~="column-total"], [part~="grand-total"] {
      border-block-start: solid --border-width(control) --color(neutral, accent);
      border-block-end: 0;
      background-color: --color(neutral, subtle);
      font-weight: --font-weight(strong);
    }

    /* Compact columns: a long column label ends in an ellipsis (its full
       text in the header's `title`), so that the table fits its tile. */
    [part~="column-header"], [part~="total-header"], [part~="cell"], [part~="row-total"], [part~="column-total"], [part~="grand-total"] {
      padding-inline: --space(2);
    }

    [part~="column-link"], [part~="column-label"] {
      display: block;
      max-inline-size: 8rem;
      margin-inline-start: auto;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    """

    stories do
      story :default do
        props label: "Volume by brewer and stage",
              row_label: "Brewer",
              unit: "L",
              row_headers: [%{id: "ana", label: "Ana"}, %{id: "bo", label: "Bo"}],
              column_headers: [
                %{id: "brewing", label: "Brewing"},
                %{id: "packaging", label: "Packaging"}
              ],
              cells: [
                %{row: "ana", column: "brewing", value: 1200.0},
                %{row: "ana", column: "packaging", value: 800.0},
                %{row: "bo", column: "brewing", value: 1500.5}
              ],
              row_totals: [%{id: "ana", value: 2000.0}, %{id: "bo", value: 1500.5}],
              column_totals: [%{id: "brewing", value: 2700.5}, %{id: "packaging", value: 800.0}],
              total: 2800.5

        part :table
        part :total_row
        part :row_total
        text :caption, "Volume by brewer and stage"
        text :corner, "Brewer"
        text :row_header, "Ana"
        text :cell, "1,200 L"
        text :grand_total, "2,800.5 L"
      end

      story :without_totals do
        props label: "Batches by brewer and stage",
              row_headers: [%{id: "ana", label: "Ana"}],
              column_headers: [%{id: "brewing", label: "Brewing"}],
              cells: [%{row: "ana", column: "brewing", value: 3.0}]

        no_part :total_row
        no_part :total_header
        text :cell, "3"
      end

      story :links do
        props label: "Batches by brewer and stage",
              row_headers: [%{id: "ana", label: "Ana", href: "/batches?brewer=ana"}],
              column_headers: [
                %{id: "brewing", label: "Brewing", href: "/batches?stage=brewing"},
                %{id: "packaging", label: "Packaging"}
              ],
              cells: [
                %{
                  row: "ana",
                  column: "brewing",
                  value: 3.0,
                  href: "/batches?brewer=ana&stage=brewing"
                },
                %{row: "ana", column: "packaging", value: 1.0}
              ]

        part :column_link
        part :row_link
        part :cell_link
        text :column_link, "Brewing"
        text :row_link, "Ana"
        text :cell_link, "3"
      end

      story :zero do
        props label: "Batches by brewer and stage",
              row_headers: [%{id: "ana", label: "Ana"}],
              column_headers: [%{id: "brewing", label: "Brewing"}],
              cells: [%{row: "ana", column: "brewing", value: 0.0, href: "/batches?brewer=ana"}]

        part :zero
        no_part :cell_link
        text :zero, "0"
      end

      story :empty do
        props label: "Volume by brewer and stage"
        part :empty
        no_part :table
        text :empty, "No data"
      end

      story :loading do
        props label: "Volume by brewer and stage", loading: true
        part :loading
        no_part :scroll
      end

      story :german do
        locale "de"

        props label: "Volumen nach Brauer und Stufe",
              row_headers: [%{id: "ana", label: "Ana"}],
              column_headers: [%{id: "brewing", label: "Brauen"}],
              cells: [%{row: "ana", column: "brewing", value: 1200.5}],
              column_totals: [%{id: "brewing", value: 1200.5}]

        text :cell, "1.200,5"
        text :total_label, "Gesamt"
      end
    end
  end
end
