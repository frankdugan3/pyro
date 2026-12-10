defmodule Pyro.Components.Table do
  @moduledoc "A plain table of rows: a header row and a body, without sort, selection or ids."
  use Pyro.Component, design: "design.json"

  @row {:map, [], open: true}

  component :table do
    propagate [:color, :font_size, :font_weight, :text_align, :letter_spacing, :text_transform]
    description "A plain table of rows: a header row and a body, without sort, selection or ids."

    guide """
    Use a table for a few rows that the user only reads, such as totals.
    Pass the rows as `rows`, each a map. Give one `col` entry for each
    column. Its `label` heads the column. Its content renders the cell of
    each row, which it gets.

    A column with `header` heads its row, as a `th`, such as a name. `label` is the caption; set
    `show_label` to show it. Use DataTable for rows that the user sorts,
    selects or opens.

    A column's `summary` is a text, such as a total that the caller has or
    formats, in a row under the rows. The row shows when a column has one;
    its first cell says "Total" when the first column has none.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the table, its caption."

    prop :show_label, :boolean,
      default: false,
      reflect?: true,
      doc:
        "When true, the caption shows over the table. Else it is for assistive technology only."

    prop :rows, {:list, @row},
      default: [],
      doc: "The rows, in order. Each column's content gets one."

    prop :empty, :string,
      text?: true,
      doc: "The text of a table with no rows. Without it, the body is empty."

    slot :col,
      arg: @row,
      texts: [:label],
      entry: [
        label: :string,
        header: {:optional, :boolean},
        align: {:optional, {:enum, [:start, :end, :center]}},
        summary: {:optional, :string}
      ],
      doc:
        "A column: its `label`, the content of its cell for each row, and its `summary` under the rows."

    messages do
      message :total, "Total",
        doc: "The label of the row of the column summaries, when the first column has none."
    end

    template ~PYRO"""
    <div>
      <table :part="table">
        <caption :part="caption">{label}</caption>
        <thead>
          <tr>
            <th :for={c <- col} :part="th" scope="col" data-align={c.align}>{c.label}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- rows} :part="row">
            <td
              :for={c <- col}
              :tag={if c.header == true, do: "th", else: "td"}
              :part="cell"
              data-align={c.align}
              data-header={c.header == true and ""}
            >
              <:slot name="col" entry={c} arg={row}></:slot>
            </td>
          </tr>
          <tr :if={Enum.empty?(rows) and empty != nil} :part="empty_row">
            <td :part="empty" colspan={Enum.count(col)}>{empty}</td>
          </tr>
        </tbody>
        <tfoot :if={Enum.any?(col, fn c -> c.summary != nil end)}>
          <tr :part="foot_row">
            <td
              :for={{c, ci} <- Enum.with_index(col)}
              :tag={if c.header == true, do: "th", else: "td"}
              :part="foot_cell"
              data-align={c.align}
            >
              <span :if={c.summary != nil} :part="summary">{c.summary}</span>
              <span :if={c.summary == nil and ci == 0} :part="foot_label">{msg(:total)}</span>
            </td>
          </tr>
        </tfoot>
      </table>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
      overflow-x: auto;
    }

    [part~="table"] {
      inline-size: 100%;
      border-collapse: collapse;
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

    :host([data-show-label]) [part~="caption"] {
      position: static;
      inline-size: auto;
      block-size: auto;
      margin: 0 0 --space(2);
      overflow: visible;
      color: --color(neutral, contrast);
      clip-path: none;
      font-weight: --font-weight(strong);
      text-align: start;
    }

    [part~="th"] {
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, accent);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.04em;
      text-align: start;
      text-transform: uppercase;
      white-space: nowrap;
    }

    [part~="cell"], [part~="empty"] {
      vertical-align: top;
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast);
      text-align: start;
    }

    [part~="cell"]:is([data-header]) {
      font-weight: --font-weight(medium);
    }

    /* The column summaries, under the rows. */
    [part~="foot-cell"] {
      vertical-align: top;
      padding: --space(2) --space(3);
      border-block-start: solid --border-width(control) --color(neutral, accent);
      color: --color(neutral, contrast);
      font-weight: --font-weight(strong);
      text-align: start;
    }

    [part~="foot-label"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      letter-spacing: 0.04em;
      text-transform: uppercase;
    }

    [part~="th"]:is([data-align="end"]), [part~="cell"]:is([data-align="end"]), [part~="foot-cell"]:is([data-align="end"]) {
      text-align: end;
    }

    [part~="th"]:is([data-align="center"]), [part~="cell"]:is([data-align="center"]), [part~="foot-cell"]:is([data-align="center"]) {
      text-align: center;
    }

    [part~="empty"] {
      color: --color(neutral, contrast_muted);
    }
    """

    stories do
      story :default do
        props label: "Ingredients",
              rows: [
                %{name: "Pale malt", amount: "4.5 kg"},
                %{name: "Cascade", amount: "60 g"}
              ]

        slots col: [
                {[label: "Ingredient", header: true], [{:arg, :name}]},
                {[label: "Amount", align: :end], [{:arg, :amount}]}
              ]

        root tag: :div
        part :caption
        text :caption, "Ingredients"
        text :th, "Ingredient"
      end

      story :shown_caption do
        props label: "Totals", show_label: true, rows: [%{name: "Volume", value: "1200 L"}]

        slots col: [
                {[label: "Measure", header: true], [{:arg, :name}]},
                {[label: "Value"], [{:arg, :value}]}
              ]

        root attrs: [data_show_label: true]
      end

      # The totals, which the caller has, under the rows; the first column
      # has none, so its footer cell says "Total".
      story :summaries do
        props label: "Hours",
              rows: [
                %{name: "Ada", paid: "40.00"},
                %{name: "Grace", paid: "38.50"}
              ]

        slots col: [
                {[label: "Employee", header: true], [{:arg, :name}]},
                {[label: "Paid", align: :end, summary: "78.50"], [{:arg, :paid}]}
              ]

        part :foot_row
        text :summary, "78.50"
        text :foot_label, "Total"
      end

      story :empty do
        props label: "Ingredients", rows: [], empty: "No ingredients yet."
        slots col: [{[label: "Ingredient"], [{:arg, :name}]}]
        part :empty
        text :empty, "No ingredients yet."
      end
    end

    conformance do
      expect "a table without rows and without an empty text has no empty row" do
        given label: "Ingredients", rows: []
        no_part :empty
      end

      expect "a table without summaries has no footer row" do
        given label: "Ingredients", rows: []
        no_part :foot_row
      end
    end
  end
end
