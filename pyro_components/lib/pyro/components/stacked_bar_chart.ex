defmodule Pyro.Components.StackedBarChart do
  @moduledoc "A stacked bar chart: a measure by group, one horizontal bar for each, split by series."
  use Pyro.Component, design: "design.json"

  @header {:map, [id: :string, label: :string, href: {:optional, :string}]}
  @cell {:map,
         [row: :string, column: :string, value: {:optional, :float}, href: {:optional, :string}]}
  @total {:map, [id: :string, value: {:optional, :float}]}

  component :stacked_bar_chart do
    description "A stacked bar chart: a measure by group, one horizontal bar for each, split by series."

    guide """
    Use a stacked bar chart to compare totals across groups and show their
    parts, such as the volume of the batches in each stage by style.
    `row_headers` are the groups, a bar each, in order, `column_headers`
    the series, the segments of each bar in order, and each item of
    `cells` the value of one group and one series; a missing or negative
    value has no segment. With `href`, the name of a group is a link. The
    longest bar is the largest total. After each bar is its total, from
    `row_totals`, or the sum of its segments. Two or more series have a
    legend.

    The bars, drawn as SVG, are hidden from assistive technology: the chart
    is a table of the groups with their totals, named by `label`, and the
    values of each segment are a table under "Show data", formatted in the
    locale with `unit` after them and, with `href`, a link. With `loading`,
    a placeholder shows; with no data, a note.

    A segment shows its group, series and value in a tip on hover and, with
    the cell's `href`, opens it, as its link in the table does; a bar's
    total shows in the tip while its group's link has the focus.
    """

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the chart."
    prop :row_headers, {:list, @header}, default: [], doc: "The groups, a bar each, in order."

    prop :column_headers, {:list, @header},
      default: [],
      doc: "The series, the segments of each bar, in order."

    prop :cells, {:list, @cell}, default: [], doc: "The values, by group and series."

    prop :row_totals, {:list, @total},
      default: [],
      doc: "The total of each group, by its id. Without one, the sum of its segments."

    prop :unit, :string, doc: "The unit after each value, such as `L`."

    prop :loading, :boolean,
      default: false,
      doc: "When true, a placeholder shows instead of the bars."

    measure :cells

    controller "chart.ts"

    messages do
      message :empty, "No data", doc: "The note of a chart without data."
      message :show_data, "Show data", doc: "The summary that opens the table of the data."
      message :total, "Total", doc: "The header of the totals of the groups."
    end

    helper :cell_of do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns {:optional, @cell}
      doc "The cell of a group and a series, or nil."

      examples [
        {[[%{row: "a", column: "ipa", value: 2.0}], "a", "ipa"],
         %{row: "a", column: "ipa", value: 2.0}},
        {[[%{row: "a", column: "ipa", value: 2.0}], "b", "ipa"], nil}
      ]

      body do
        Enum.find(cells, fn c -> c.row == row and c.column == column end)
      end
    end

    helper :href_of do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns {:optional, :string}
      doc "The link of a group and a series, or nil."

      examples [
        {[[%{row: "a", column: "ipa", value: 2.0, href: "/x"}], "a", "ipa"], "/x"},
        {[[], "a", "ipa"], nil}
      ]

      body do
        (Enum.find(cells, fn c -> c.row == row and c.column == column end) ||
           %{row: row, column: column, value: nil, href: nil}).href
      end
    end

    helper :value_of do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns {:optional, :float}
      doc "The value of a group and a series, or nil."
      examples [{[[%{row: "a", column: "ipa", value: 2.0}], "a", "ipa"], 2}]

      body do
        (Enum.find(cells, fn c -> c.row == row and c.column == column end) ||
           %{row: row, column: column, value: nil}).value
      end
    end

    helper :part_of do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns :float
      doc "The positive value of a group and a series, or 0."

      examples [
        {[[%{row: "a", column: "ipa", value: 2.0}], "a", "ipa"], 2},
        {[[%{row: "a", column: "ipa", value: -2.0}], "a", "ipa"], 0},
        {[[], "a", "ipa"], 0}
      ]

      body do
        if (value_of(cells, row, column) || 0.0) > 0,
          do: value_of(cells, row, column) || 0.0,
          else: 0.0
      end
    end

    helper :stacked do
      arg :cells, {:list, @cell}
      arg :columns, {:list, :string}
      arg :row, :string
      arg :i, :integer
      returns :float
      doc "The end of the segment at `i` (from 0) of a group: its value and the values before it."

      examples [
        {[
           [%{row: "a", column: "x", value: 2.0}, %{row: "a", column: "y", value: 3.5}],
           ["x", "y"],
           "a",
           1
         ], 5.5},
        {[[], ["x"], "a", -1], 0}
      ]

      body do
        if i < 0,
          do: 0.0,
          else:
            part_of(cells, row, list_at(columns, i) || "") +
              stacked(cells, columns, row, i - 1)
      end
    end

    helper :ids do
      arg :headers, {:list, @header}
      returns {:list, :string}
      doc "The ids of the headers, in order."
      examples [{[[%{id: "a", label: "A"}, %{id: "b", label: "B"}]], ["a", "b"]}]

      body do
        Enum.map(headers, fn h -> h.id end)
      end
    end

    helper :largest do
      arg :values, {:list, :float}
      returns :float
      doc "The largest of the values and 0."
      examples [{[[3, 7.5, 1]], 7.5}, {[[]], 0}]

      body do
        Enum.find(values, fn v -> v >= 0 and Enum.all?(values, fn w -> w <= v end) end) || 0
      end
    end

    helper :longest do
      arg :rows, {:list, :string}
      arg :columns, {:list, :string}
      arg :cells, {:list, @cell}
      returns :float
      doc "The sum of the segments of the longest bar, or 0."

      examples [
        {[
           ["a", "b"],
           ["x", "y"],
           [
             %{row: "a", column: "x", value: 2.0},
             %{row: "a", column: "y", value: 3.0},
             %{row: "b", column: "x", value: 4.0}
           ]
         ], 5}
      ]

      body do
        largest(Enum.map(rows, fn r -> stacked(cells, columns, r, Enum.count(columns) - 1) end))
      end
    end

    helper :total_value do
      arg :totals, {:list, @total}
      arg :id, :string
      returns {:optional, :float}
      doc "The total of a group, or nil."

      examples [
        {[[%{id: "a", value: 2000.0}], "a"], 2000},
        {[[%{id: "a", value: 2000.0}], "b"], nil}
      ]

      body do
        (Enum.find(totals, fn t -> t.id == id end) || %{id: id, value: nil}).value
      end
    end

    helper :percent do
      arg :thousandths, :integer
      returns :string
      doc "Thousandths as a percent with one decimal."
      examples [{[250], "25.0%"}, {[667], "66.7%"}, {[0], "0.0%"}]

      body do
        Integer.to_string(div(thousandths, 10)) <>
          "." <> Integer.to_string(rem(thousandths, 10)) <> "%"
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
             <a :if={c != nil and c.value != nil and c.href != nil} :part="cell_link" href={c.href}>
               <.number n={c.value} />
             </a>
             <.number :if={c != nil and c.href == nil} n={c.value} />
             """,
             args: [c: {:optional, @cell}]

    template ~PYRO"""
    <div aria-busy={loading}>
      <Pyro.Components.Skeleton :if={loading} :part="loading" shape={:list} rows={3} />
      <p
        :if={not loading and (Enum.empty?(row_headers) or Enum.empty?(column_headers))}
        :part="empty"
      >
        {msg(:empty)}
      </p>
      <table
        :if={not loading and not Enum.empty?(row_headers) and not Enum.empty?(column_headers)}
        :part="table"
      >
        <caption :part="caption">{label}</caption>
        <tbody>
          <tr
            :for={r <- row_headers}
            :key={r.id}
            :part="row"
            data-id={r.id}
            data-tip={r.label <>
              ": " <>
              if unit != nil,
                do:
                  format(
                    total_value(row_totals, r.id) ||
                      stacked(cells, ids(column_headers), r.id, Enum.count(column_headers) - 1),
                    :number
                  ) <> " " <> unit,
                else:
                  format(
                    total_value(row_totals, r.id) ||
                      stacked(cells, ids(column_headers), r.id, Enum.count(column_headers) - 1),
                    :number
                  )}
          >
            <th :part="name" scope="row">
              <a :if={r.href != nil} :part="link" href={r.href}>{r.label}</a>
              <span :else :part="text">{r.label}</span>
            </th>
            <td :part="track" data-tip-anchor="">
              <svg :part="bar" aria-hidden="true" width="100%" height="100%">
                <g
                  :for={{c, i} <- Enum.with_index(column_headers)}
                  :key={c.id}
                  :part="slice"
                  data-column={c.id}
                  data-tip={r.label <>
                    " · " <>
                    c.label <>
                    ": " <>
                    if unit != nil,
                      do: format(value_of(cells, r.id, c.id) || 0.0, :number) <> " " <> unit,
                      else: format(value_of(cells, r.id, c.id) || 0.0, :number)}
                >
                  <a :part="segment_link" href={href_of(cells, r.id, c.id)} tabindex="-1">
                    <rect
                      :part="segment"
                      data-series={rem(i, 8)}
                      fill="currentColor"
                      y="0"
                      height="100%"
                      x={percent(
                        per_mille(
                          stacked(cells, ids(column_headers), r.id, i - 1),
                          longest(ids(row_headers), ids(column_headers), cells)
                        )
                      )}
                      width={percent(
                        per_mille(
                          stacked(cells, ids(column_headers), r.id, i),
                          longest(ids(row_headers), ids(column_headers), cells)
                        ) -
                          per_mille(
                            stacked(cells, ids(column_headers), r.id, i - 1),
                            longest(ids(row_headers), ids(column_headers), cells)
                          )
                      )}
                    >
                    </rect>
                  </a>
                </g>
              </svg>
            </td>
            <td :part="value">
              <.number n={total_value(row_totals, r.id) ||
                stacked(cells, ids(column_headers), r.id, Enum.count(column_headers) - 1)} />
            </td>
          </tr>
        </tbody>
      </table>
      <ul
        :if={not loading and not Enum.empty?(row_headers) and Enum.count(column_headers) > 1}
        :part="legend"
      >
        <li
          :for={{c, i} <- Enum.with_index(column_headers)}
          :key={c.id}
          :part="legend_item"
          data-series={rem(i, 8)}
        >
          <span :part="swatch"></span>{c.label}
        </li>
      </ul>
      <details
        :if={not loading and not Enum.empty?(row_headers) and not Enum.empty?(column_headers)}
        :part="details"
      >
        <summary :part="summary">{msg(:show_data)}</summary>
        <table :part="data">
          <caption :part="data_caption">{label}</caption>
          <thead>
            <tr>
              <td></td>
              <th :for={c <- column_headers} :key={c.id} :part="column_header" scope="col">
                {c.label}
              </th>
              <th :part="total_header" scope="col">{msg(:total)}</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={r <- row_headers} :key={r.id} :part="data_row" data-id={r.id}>
              <th :part="row_header" scope="row">
                <a :if={r.href != nil} :part="row_link" href={r.href}>{r.label}</a>
                <span :else>{r.label}</span>
              </th>
              <td :for={c <- column_headers} :key={c.id} :part="cell" data-column={c.id}>
                <.cell c={cell_of(cells, r.id, c.id)} />
              </td>
              <td :part="row_total">
                <.number n={total_value(row_totals, r.id) ||
                  stacked(cells, ids(column_headers), r.id, Enum.count(column_headers) - 1)} />
              </td>
            </tr>
          </tbody>
        </table>
      </details>
      <div :part="tip" popover="manual" aria-hidden="true"></div>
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

    [part~="table"] {
      inline-size: 100%;
      border-collapse: separate;
      border-spacing: 0 --space(1);
      font-size: --font-size(control);
      font-variant-numeric: tabular-nums;
    }

    [part~="caption"], [part~="data-caption"] {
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

    [part~="name"] {
      padding-inline-end: --space(3);
      color: --color(neutral, contrast);
      font-weight: --font-weight(regular);
      text-align: start;
      white-space: nowrap;
    }

    [part~="link"], [part~="row-link"], [part~="cell-link"] {
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.2em;

      &:focus-visible {
        border-radius: --radius(small);
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="track"] {
      inline-size: 100%;
      min-inline-size: --size(track_code);
      block-size: --space(5);
      padding: 0;
    }

    [part~="bar"] {
      display: block;
      inline-size: 100%;
      block-size: --space(5);
      overflow: visible;
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
    }

    [part~="value"] {
      padding-inline-start: --space(3);
      color: --color(neutral, contrast);
      text-align: end;
      white-space: nowrap;
    }

    [part~="legend"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1) --space(4);
      margin: 0;
      padding: 0;
      color: --color(neutral, contrast);
      font-size: --font-size(caption);
      list-style: none;
    }

    [part~="legend-item"] {
      display: flex;
      gap: --space(1);
      align-items: center;
    }

    [part~="swatch"] {
      inline-size: --space(3);
      block-size: --space(3);
      border-radius: --radius(small);
      background-color: var(--_chart-series);
      forced-color-adjust: none;
    }

    [part~="segment"] {
      color: var(--_chart-series);
    }

    /* The categorical palette of the design (the roles chart_1 to chart_8):
       neighbors differ in hue and in lightness, each meets 3:1 on the surface. */
    [part~="segment"], [part~="legend-item"] {
      --_chart-series: --color(chart_1, accent);
    }

    [part~="segment"]:is([data-series="1"]), [part~="legend-item"]:is([data-series="1"]) {
      --_chart-series: --color(chart_2, contrast_muted);
    }

    [part~="segment"]:is([data-series="2"]), [part~="legend-item"]:is([data-series="2"]) {
      --_chart-series: --color(chart_3, accent);
    }

    [part~="segment"]:is([data-series="3"]), [part~="legend-item"]:is([data-series="3"]) {
      --_chart-series: --color(chart_4, contrast_muted);
    }

    [part~="segment"]:is([data-series="4"]), [part~="legend-item"]:is([data-series="4"]) {
      --_chart-series: --color(chart_5, accent);
    }

    [part~="segment"]:is([data-series="5"]), [part~="legend-item"]:is([data-series="5"]) {
      --_chart-series: --color(chart_6, contrast_muted);
    }

    [part~="segment"]:is([data-series="6"]), [part~="legend-item"]:is([data-series="6"]) {
      --_chart-series: --color(chart_7, accent);
    }

    [part~="segment"]:is([data-series="7"]), [part~="legend-item"]:is([data-series="7"]) {
      --_chart-series: --color(chart_8, contrast_muted);
    }

    [part~="details"] {
      margin-block-start: --space(2);
      font-size: --font-size(small);
    }

    [part~="summary"] {
      inline-size: fit-content;
      border-radius: --radius(small);
      color: --color(primary, contrast);
      cursor: pointer;

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="data"] {
      margin-block-start: --space(2);
      border-collapse: collapse;
      font-variant-numeric: tabular-nums;
    }

    [part~="column-header"], [part~="total-header"], [part~="row-header"], [part~="cell"], [part~="row-total"] {
      padding: --space(1) --space(2);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast);
      white-space: nowrap;
    }

    [part~="column-header"], [part~="total-header"], [part~="cell"], [part~="row-total"] {
      text-align: end;
    }

    [part~="row-header"] {
      font-weight: --font-weight(regular);
      text-align: start;
    }

    [part~="row-total"] {
      font-weight: --font-weight(strong);
    }

    [part~="slice"]:hover [part~="segment"] {
      filter: brightness(1.15);
    }

    [part~="segment-link"]:is([href]) {
      cursor: pointer;
    }

    /* The tip of a part, in the top layer by the pointer (`chart.ts`). */
    [part~="tip"] {
      position: fixed;
      inset: auto;
      margin: 0;
      padding: --space(1) --space(2);
      border: 0;
      border-radius: --radius(small);
      background-color: --color(neutral, contrast);
      color: --color(neutral, surface);
      box-shadow: --shadow(floating);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
      line-height: 1.3;
      white-space: nowrap;
      pointer-events: none;
      translate: -50% calc(-100% - --space(2));
    }
    """

    stories do
      story :default do
        props label: "Volume by stage and style",
              unit: "L",
              row_headers: [
                %{id: "brewing", label: "Brewing"},
                %{id: "fermenting", label: "Fermenting"}
              ],
              column_headers: [%{id: "ipa", label: "IPA"}, %{id: "stout", label: "Stout"}],
              cells: [
                %{row: "brewing", column: "ipa", value: 1200.0},
                %{row: "brewing", column: "stout", value: 400.0},
                %{row: "fermenting", column: "ipa", value: 3000.5}
              ]

        part :table
        part :segment
        part :legend
        part :details
        text :caption, "Volume by stage and style"
        text :name, "Brewing"
        text :value, "1,600 L"
        text :legend_item, "IPA"
        text :summary, "Show data"
        text :cell, "1,200 L"
        text :row_total, "1,600 L"
        no_part :empty
      end

      story :totals do
        props label: "Batches by stage and style",
              row_headers: [%{id: "brewing", label: "Brewing"}],
              column_headers: [%{id: "ipa", label: "IPA"}],
              cells: [%{row: "brewing", column: "ipa", value: 3.0}],
              row_totals: [%{id: "brewing", value: 4.0}]

        no_part :legend
        text :value, "4"
        text :cell, "3"
      end

      story :links do
        props label: "Batches by stage and style",
              row_headers: [
                %{id: "planned", label: "Planned", href: "/batches?stage=planned"},
                %{id: "dumped", label: "Dumped"}
              ],
              column_headers: [%{id: "ipa", label: "IPA"}, %{id: "stout", label: "Stout"}],
              cells: [
                %{
                  row: "planned",
                  column: "ipa",
                  value: 2.0,
                  href: "/batches?stage=planned&style=ipa"
                },
                %{row: "planned", column: "stout", value: 1.0}
              ]

        part :link
        part :text
        part :cell_link
        text :link, "Planned"
        text :cell_link, "2"
      end

      story :empty do
        props label: "Volume by stage and style"
        part :empty
        no_part :table
        no_part :details
        text :empty, "No data"
      end

      story :loading do
        props label: "Volume by stage and style", loading: true
        part :loading
        no_part :table
      end

      story :german do
        locale "de"

        props label: "Volumen nach Stufe und Stil",
              unit: "L",
              row_headers: [%{id: "brewing", label: "Brauen"}],
              column_headers: [%{id: "ipa", label: "IPA"}],
              cells: [%{row: "brewing", column: "ipa", value: 1200.5}]

        text :value, "1.200,5 L"
        text :summary, "Daten anzeigen"
        text :column_header, "IPA"
      end

      story :german_empty do
        locale "de"
        props label: "Volumen nach Stufe und Stil"
        text :empty, "Keine Daten"
      end
    end
  end
end
