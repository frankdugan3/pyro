defmodule Pyro.Components.AreaChart do
  @moduledoc "An area chart: a measure over ordered groups, such as weeks, with the series stacked."
  use Pyro.Component, design: "design.json"

  @header {:map, [id: :string, label: :string, href: {:optional, :string}]}
  @cell {:map,
         [row: :string, column: :string, value: {:optional, :float}, href: {:optional, :string}]}

  component :area_chart do
    description "An area chart: a measure over ordered groups, such as weeks, with the series stacked."

    guide """
    Use an area chart to show how a total and its parts change over ordered
    groups, such as the volume brewed each week by style. `row_headers` are
    the groups along the axis, in order, `column_headers` the series, each
    an area on top of the one before, and each item of `cells` the value of
    one group and one series; a missing or negative value adds nothing.
    With `period`, the ids of the groups are dates, the first day of each
    day, week or month, and show as dates; without it, their labels show.
    The axis goes from 0 to the largest total. Two or more series have a
    legend.

    The areas, drawn as SVG, are hidden from assistive technology. The
    data is a table under "Show data", with `label` as its caption, each
    value formatted in the locale with `unit` after it and, with `href`, a
    link. With `loading`, a placeholder shows; with no data, a note.
    """

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the chart."
    prop :row_headers, {:list, @header}, default: [], doc: "The groups along the axis, in order."

    prop :column_headers, {:list, @header},
      default: [],
      doc: "The series, in order: each is stacked on the one before."

    prop :cells, {:list, @cell}, default: [], doc: "The values, by group and series."

    prop :period, {:enum, [:day, :week, :month]},
      doc: "The bucket of the dates: the ids of the groups are their first days."

    prop :unit, :string, doc: "The unit after each value, such as `L`."

    prop :loading, :boolean,
      default: false,
      doc: "When true, a placeholder shows instead of the chart."

    measure :cells

    controller "chart.ts"

    messages do
      message :empty, "No data", doc: "The note of a chart without data."
      message :show_data, "Show data", doc: "The summary that opens the table of the data."
    end

    helper :cell_of do
      arg :cells, {:list, @cell}
      arg :row, :string
      arg :column, :string
      returns {:optional, @cell}
      doc "The cell of a group and a series, or nil."

      examples [
        {[[%{row: "w1", column: "ipa", value: 2.0}], "w1", "ipa"],
         %{row: "w1", column: "ipa", value: 2.0}},
        {[[%{row: "w1", column: "ipa", value: 2.0}], "w2", "ipa"], nil}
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
        {[[%{row: "w1", column: "ipa", value: 2.0, href: "/x"}], "w1", "ipa"], "/x"},
        {[[], "w1", "ipa"], nil}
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

      examples [
        {[[%{row: "w1", column: "ipa", value: 2.0}], "w1", "ipa"], 2},
        {[[%{row: "w1", column: "ipa", value: 2.0}], "w1", "stout"], nil}
      ]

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
        {[[%{row: "w1", column: "ipa", value: 2.0}], "w1", "ipa"], 2},
        {[[%{row: "w1", column: "ipa", value: -2.0}], "w1", "ipa"], 0},
        {[[], "w1", "ipa"], 0}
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
      doc "The top of the series at `i` (from 0) in a group: its value and the values under it."

      examples [
        {[
           [%{row: "w1", column: "a", value: 2.0}, %{row: "w1", column: "b", value: 3.5}],
           ["a", "b"],
           "w1",
           1
         ], 5.5},
        {[[%{row: "w1", column: "a", value: 2.0}], ["a", "b"], "w1", 0], 2},
        {[[], ["a"], "w1", -1], 0}
      ]

      body do
        if i < 0,
          do: 0.0,
          else:
            part_of(cells, row, list_at(columns, i) || "") +
              stacked(cells, columns, row, i - 1)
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

    helper :ids do
      arg :headers, {:list, @header}
      returns {:list, :string}
      doc "The ids of the headers, in order."
      examples [{[[%{id: "a", label: "A"}, %{id: "b", label: "B"}]], ["a", "b"]}]

      body do
        Enum.map(headers, fn h -> h.id end)
      end
    end

    helper :reversed do
      arg :ids, {:list, :string}
      returns {:list, :string}
      doc "The ids, last first."
      examples [{[["a", "b", "c"]], ["c", "b", "a"]}, {[[]], []}]

      body do
        Enum.map(ids, fn key -> list_at(ids, Enum.count(ids) - 1 - list_index(ids, key)) || "" end)
      end
    end

    helper :top do
      arg :rows, {:list, :string}
      arg :columns, {:list, :string}
      arg :cells, {:list, @cell}
      returns :float
      doc "The top of the axis: the largest total of a group, or 0."

      examples [
        {[
           ["w1", "w2"],
           ["a", "b"],
           [
             %{row: "w1", column: "a", value: 2.0},
             %{row: "w1", column: "b", value: 3.0},
             %{row: "w2", column: "a", value: 4.0}
           ]
         ], 5}
      ]

      body do
        largest(Enum.map(rows, fn r -> stacked(cells, columns, r, Enum.count(columns) - 1) end))
      end
    end

    helper :edge do
      arg :rows, {:list, :string}
      arg :order, {:list, :string}
      arg :columns, {:list, :string}
      arg :cells, {:list, @cell}
      arg :i, :integer
      arg :top, :float
      returns {:list, :string}

      doc "The top of the series at `i` in each group of `order`, as `x,y` in the 1000 by 400 plot; `rows` places the groups."

      examples [
        {[["a", "b"], ["a", "b"], ["x"], [%{row: "b", column: "x", value: 10.0}], 0, 10],
         ["0,400", "1000,0"]},
        {[["a", "b"], ["b", "a"], ["x"], [], -1, 10], ["1000,400", "0,400"]},
        {[["a"], ["a"], ["x"], [], 0, 0], ["500,400"]}
      ]

      body do
        Enum.map(order, fn r ->
          Integer.to_string(
            if Enum.count(rows) < 2,
              do: 500,
              else: per_mille(list_index(rows, r), Enum.count(rows) - 1)
          ) <>
            "," <>
            Integer.to_string(400 - div(per_mille(stacked(cells, columns, r, i), top) * 2, 5))
        end)
      end
    end

    helper :label_of do
      arg :rows, {:list, @header}
      arg :row, :string
      returns :string
      doc "The label of a group, or its id."
      examples [{[[%{id: "a", label: "A"}], "a"], "A"}, {[[], "b"], "b"}]

      body do
        (Enum.find(rows, fn r -> r.id == row end) || %{id: row, label: row}).label
      end
    end

    helper :points do
      arg :rows, {:list, :string}
      arg :columns, {:list, :string}
      arg :cells, {:list, @cell}
      arg :i, :integer
      arg :top, :float
      returns {:list, {:map, [id: :string, x: :integer, y: :integer]}}

      doc "The top of the series at `i` in each group with a value, as points of the 1000 by 400 plot."

      examples [
        {[["a", "b"], ["x"], [%{row: "b", column: "x", value: 10.0}], 0, 10],
         [%{id: "b", x: 1000, y: 0}]},
        {[["a"], ["x"], [%{row: "a", column: "x", value: 5.0}], 0, 10],
         [%{id: "a", x: 500, y: 200}]}
      ]

      body do
        Enum.map(
          Enum.filter(rows, fn r -> value_of(cells, r, list_at(columns, i) || "") != nil end),
          fn r ->
            %{
              id: r,
              x:
                if(Enum.count(rows) < 2,
                  do: 500,
                  else: per_mille(list_index(rows, r), Enum.count(rows) - 1)
                ),
              y: 400 - div(per_mille(stacked(cells, columns, r, i), top) * 2, 5)
            }
          end
        )
      end
    end

    helper :ends do
      arg :rows, {:list, @header}
      returns {:list, @header}
      doc "The first and the last group, the ticks of the axis."

      examples [
        {[[%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}]],
         [%{id: "a", label: "A"}, %{id: "c", label: "C"}]}
      ]

      body do
        Enum.filter(rows, fn r ->
          list_index(Enum.map(rows, fn h -> h.id end), r.id) == 0 or
            list_after(Enum.map(rows, fn h -> h.id end), r.id) == nil
        end)
      end
    end

    fragment :group,
             ~PYRO"""
             <span :if={period == nil}>{h.label}</span>
             <span :if={period == :month}>{format(h.id, :date, month: :short, year: :numeric)}</span>
             <span :if={period == :day or period == :week}>
               {format(h.id, :date, month: :short, day: :numeric)}
             </span>
             """,
             args: [h: @header]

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
      <div
        :if={not loading and not Enum.empty?(row_headers) and not Enum.empty?(column_headers)}
        :part="chart"
      >
        <div :part="axis" aria-hidden="true">
          <span :part="axis_top">
            <.number n={top(ids(row_headers), ids(column_headers), cells)} />
          </span>
          <span :part="axis_bottom"><.number n={0.0} /></span>
        </div>
        <svg :part="plot" aria-hidden="true" viewBox="0 0 1000 400">
          <g
            :for={{c, i} <- Enum.with_index(column_headers)}
            :key={c.id}
            :part="series"
            data-series={rem(i, 8)}
          >
            <polygon
              :part="area"
              fill="currentColor"
              fill-opacity="0.35"
              points={join(
                edge(
                  ids(row_headers),
                  ids(row_headers),
                  ids(column_headers),
                  cells,
                  i,
                  top(ids(row_headers), ids(column_headers), cells)
                ) ++
                  edge(
                    ids(row_headers),
                    reversed(ids(row_headers)),
                    ids(column_headers),
                    cells,
                    i - 1,
                    top(ids(row_headers), ids(column_headers), cells)
                  ),
                " "
              )}
            >
            </polygon>
            <polyline
              :part="line"
              fill="none"
              stroke="currentColor"
              stroke-width="2"
              stroke-linejoin="round"
              vector-effect="non-scaling-stroke"
              points={join(
                edge(
                  ids(row_headers),
                  ids(row_headers),
                  ids(column_headers),
                  cells,
                  i,
                  top(ids(row_headers), ids(column_headers), cells)
                ),
                " "
              )}
            >
            </polyline>
            <g
              :for={pt <-
                points(
                  ids(row_headers),
                  ids(column_headers),
                  cells,
                  i,
                  top(ids(row_headers), ids(column_headers), cells)
                )}
              :key={pt.id}
              :part="point"
              data-tip={c.label <>
                " · " <>
                if(period == nil,
                  do: label_of(row_headers, pt.id),
                  else:
                    if(period == :month,
                      do: format(pt.id, :date, month: :short, year: :numeric),
                      else: format(pt.id, :date, month: :short, day: :numeric)
                    )
                ) <>
                ": " <>
                if(unit != nil,
                  do: format(value_of(cells, pt.id, c.id) || 0.0, :number) <> " " <> unit,
                  else: format(value_of(cells, pt.id, c.id) || 0.0, :number)
                )}
            >
              <a :part="point_link" href={href_of(cells, pt.id, c.id)} tabindex="-1">
                <circle :part="hit" fill="transparent" r="22" cx={pt.x} cy={pt.y}></circle>
                <circle :part="marker" fill="currentColor" r="7" cx={pt.x} cy={pt.y}></circle>
              </a>
            </g>
          </g>
        </svg>
        <div :part="ticks" aria-hidden="true">
          <span :for={r <- ends(row_headers)} :key={r.id} :part="tick"><.group h={r} /></span>
        </div>
        <ul :if={Enum.count(column_headers) > 1} :part="legend">
          <li
            :for={{c, i} <- Enum.with_index(column_headers)}
            :key={c.id}
            :part="legend_item"
            data-series={rem(i, 8)}
          >
            <span :part="swatch"></span>{c.label}
          </li>
        </ul>
      </div>
      <details
        :if={not loading and not Enum.empty?(row_headers) and not Enum.empty?(column_headers)}
        :part="details"
      >
        <summary :part="summary">{msg(:show_data)}</summary>
        <table :part="table">
          <caption :part="caption">{label}</caption>
          <thead>
            <tr>
              <td></td>
              <th :for={c <- column_headers} :key={c.id} :part="column_header" scope="col">
                {c.label}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={r <- row_headers} :key={r.id} :part="row" data-id={r.id}>
              <th :part="row_header" scope="row">
                <a :if={r.href != nil} :part="row_link" href={r.href}><.group h={r} /></a>
                <.group :else h={r} />
              </th>
              <td :for={c <- column_headers} :key={c.id} :part="cell" data-column={c.id}>
                <.cell c={cell_of(cells, r.id, c.id)} />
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

    [part~="chart"] {
      display: grid;
      grid-template-columns: auto 1fr;
      gap: --space(1) --space(2);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
    }

    [part~="axis"] {
      display: flex;
      flex-direction: column;
      justify-content: space-between;
      color: --color(neutral, contrast_muted);
      text-align: end;
      white-space: nowrap;
    }

    [part~="plot"] {
      display: block;
      inline-size: 100%;
      block-size: auto;
      aspect-ratio: 5 / 2;
      overflow: visible;
      border-block-end: solid --border-width(control) --color(neutral, accent);
    }

    [part~="ticks"] {
      display: flex;
      grid-column: 2;
      justify-content: space-between;
      color: --color(neutral, contrast_muted);
      white-space: nowrap;
    }

    [part~="legend"] {
      display: flex;
      flex-wrap: wrap;
      grid-column: 2;
      gap: --space(1) --space(4);
      margin: 0;
      padding: 0;
      color: --color(neutral, contrast);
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

    [part~="series"] {
      color: var(--_chart-series);
    }

    /* The categorical palette of the design (the roles chart_1 to chart_8):
       neighbors differ in hue and in lightness, each meets 3:1 on the surface. */
    [part~="series"], [part~="legend-item"] {
      --_chart-series: --color(chart_1, accent);
    }

    [part~="series"]:is([data-series="1"]), [part~="legend-item"]:is([data-series="1"]) {
      --_chart-series: --color(chart_2, contrast_muted);
    }

    [part~="series"]:is([data-series="2"]), [part~="legend-item"]:is([data-series="2"]) {
      --_chart-series: --color(chart_3, accent);
    }

    [part~="series"]:is([data-series="3"]), [part~="legend-item"]:is([data-series="3"]) {
      --_chart-series: --color(chart_4, contrast_muted);
    }

    [part~="series"]:is([data-series="4"]), [part~="legend-item"]:is([data-series="4"]) {
      --_chart-series: --color(chart_5, accent);
    }

    [part~="series"]:is([data-series="5"]), [part~="legend-item"]:is([data-series="5"]) {
      --_chart-series: --color(chart_6, contrast_muted);
    }

    [part~="series"]:is([data-series="6"]), [part~="legend-item"]:is([data-series="6"]) {
      --_chart-series: --color(chart_7, accent);
    }

    [part~="series"]:is([data-series="7"]), [part~="legend-item"]:is([data-series="7"]) {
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

    [part~="table"] {
      margin-block-start: --space(2);
      border-collapse: collapse;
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

    [part~="column-header"], [part~="row-header"], [part~="cell"] {
      padding: --space(1) --space(2);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast);
      white-space: nowrap;
    }

    [part~="column-header"], [part~="cell"] {
      text-align: end;
    }

    [part~="row-header"] {
      font-weight: --font-weight(regular);
      text-align: start;
    }

    [part~="row-link"], [part~="cell-link"] {
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.2em;

      &:focus-visible {
        border-radius: --radius(small);
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    /* A point shows on hover only: the areas carry the data. */
    [part~="marker"] {
      opacity: 0;
    }

    [part~="point"]:hover [part~="marker"] {
      opacity: 1;
    }

    [part~="point-link"]:is([href]) {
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
        props label: "Volume by week and style",
              unit: "L",
              row_headers: [
                %{id: "w1", label: "Week 1"},
                %{id: "w2", label: "Week 2"},
                %{id: "w3", label: "Week 3"}
              ],
              column_headers: [%{id: "ipa", label: "IPA"}, %{id: "stout", label: "Stout"}],
              cells: [
                %{row: "w1", column: "ipa", value: 1200.0},
                %{row: "w2", column: "ipa", value: 1800.5},
                %{row: "w3", column: "ipa", value: 900.0},
                %{row: "w1", column: "stout", value: 400.0},
                %{row: "w3", column: "stout", value: 700.0}
              ]

        part :plot
        part :area
        part :line
        part :legend
        part :details
        text :summary, "Show data"
        text :caption, "Volume by week and style"
        text :legend_item, "IPA"
        text :tick, "Week 1"
        text :row_header, "Week 1"
        text :cell, "1,200 L"
        text :axis_top, "1,800.5 L"
        no_part :empty
      end

      story :one_series do
        props label: "Batches by week",
              row_headers: [%{id: "w1", label: "Week 1"}, %{id: "w2", label: "Week 2"}],
              column_headers: [%{id: "count", label: "Batches"}],
              cells: [
                %{row: "w1", column: "count", value: 3.0},
                %{row: "w2", column: "count", value: 5.0}
              ]

        part :area
        no_part :legend
        text :axis_top, "5"
      end

      story :links do
        props label: "Batches by week",
              row_headers: [
                %{id: "w1", label: "Week 1", href: "/batches?week=1"},
                %{id: "w2", label: "Week 2"}
              ],
              column_headers: [%{id: "count", label: "Batches"}],
              cells: [
                %{row: "w1", column: "count", value: 3.0, href: "/batches?week=1"},
                %{row: "w2", column: "count", value: 5.0}
              ]

        part :row_link
        part :cell_link
        text :cell_link, "3"
      end

      story :months do
        props label: "Volume by month",
              period: :month,
              row_headers: [
                %{id: "2026-10-01", label: "October"},
                %{id: "2026-11-01", label: "November"}
              ],
              column_headers: [%{id: "volume", label: "Volume"}],
              cells: [
                %{row: "2026-10-01", column: "volume", value: 5200.0},
                %{row: "2026-11-01", column: "volume", value: 4100.0}
              ]

        text :tick, "Oct 2026"
        text :row_header, "Oct 2026"
      end

      story :empty do
        props label: "Volume by week"
        part :empty
        no_part :chart
        no_part :details
        text :empty, "No data"
      end

      story :loading do
        props label: "Volume by week", loading: true
        part :loading
        no_part :chart
      end

      story :german do
        locale "de"

        props label: "Volumen nach Monat",
              unit: "L",
              period: :month,
              row_headers: [%{id: "2026-11-01", label: "November"}],
              column_headers: [%{id: "volume", label: "Volumen"}],
              cells: [%{row: "2026-11-01", column: "volume", value: 1200.5}]

        text :summary, "Daten anzeigen"
        text :cell, "1.200,5 L"
        text :tick, "Nov. 2026"
      end

      story :german_empty do
        locale "de"
        props label: "Volumen nach Monat"
        text :empty, "Keine Daten"
      end
    end
  end
end
