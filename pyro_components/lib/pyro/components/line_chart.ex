defmodule Pyro.Components.LineChart do
  @moduledoc "A line chart: a measure over ordered groups, such as weeks, one line for each series."
  use Pyro.Component, design: "design.json"

  @header {:map, [id: :string, label: :string, href: {:optional, :string}]}
  @cell {:map,
         [row: :string, column: :string, value: {:optional, :float}, href: {:optional, :string}]}

  component :line_chart do
    description "A line chart: a measure over ordered groups, such as weeks, one line for each series."

    guide """
    Use a line chart to show how a number changes over ordered groups, such
    as the volume brewed each week. `row_headers` are the groups along the
    axis, in order, `column_headers` the series, a line each, and each item
    of `cells` the value of one group and one series; a missing value has
    no point. With `period`, the ids of the groups are dates, the first day
    of each day, week or month, and show as dates; without it, their
    labels show. The value axis goes to the largest value, from 0 when the
    smallest value is at most a quarter of it, else from near the smallest
    value, so that small changes show; a negative value is always on it.
    Set `zero` for a count or a sum, whose axis should always start at 0.
    Two or more series have a legend.

    The lines, drawn as SVG, are hidden from assistive technology. The
    data is a table under "Show data", with `label` as its caption, each
    value formatted in the locale with `unit` after it and, with `href`, a
    link. With `loading`, a placeholder shows; with no data, a note.
    """

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the chart."
    prop :row_headers, {:list, @header}, default: [], doc: "The groups along the axis, in order."
    prop :column_headers, {:list, @header}, default: [], doc: "The series, a line each, in order."
    prop :cells, {:list, @cell}, default: [], doc: "The values, by group and series."

    prop :period, {:enum, [:day, :week, :month]},
      doc: "The bucket of the dates: the ids of the groups are their first days."

    prop :unit, :string, doc: "The unit after each value, such as `L`."

    prop :zero, :boolean,
      default: false,
      doc:
        "When true, the value axis starts at 0, as a count or a sum should. Without it, the axis starts at 0 when the smallest value is at most a quarter of the largest, else near the smallest value."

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

    helper :largest do
      arg :values, {:list, :float}
      returns :float
      doc "The largest of the values and 0."
      examples [{[[3, 7.5, 1]], 7.5}, {[[-3]], 0}, {[[]], 0}]

      body do
        Enum.find(values, fn v -> v >= 0 and Enum.all?(values, fn w -> w <= v end) end) || 0
      end
    end

    helper :smallest do
      arg :values, {:list, :float}
      returns :float
      doc "The smallest of the values and 0."
      examples [{[[3, -2.5, 1]], -2.5}, {[[3]], 0}, {[[]], 0}]

      body do
        Enum.find(values, fn v -> v <= 0 and Enum.all?(values, fn w -> w >= v end) end) || 0
      end
    end

    helper :present do
      arg :cells, {:list, @cell}
      returns {:list, :float}
      doc "The values of the cells that have one."
      examples [{[[%{row: "a", column: "x", value: 3}, %{row: "b", column: "x"}]], [3]}]

      body do
        Enum.map(Enum.filter(cells, fn c -> c.value != nil end), fn c -> c.value || 0 end)
      end
    end

    helper :low_of do
      arg :cells, {:list, @cell}
      returns :float
      doc "The smallest value, or 0 without values."

      examples [
        {[[%{row: "a", column: "x", value: 3}, %{row: "b", column: "x", value: 2}]], 2},
        {[[]], 0}
      ]

      body do
        Enum.find(present(cells), fn v -> Enum.all?(present(cells), fn w -> w >= v end) end) || 0
      end
    end

    helper :high_of do
      arg :cells, {:list, @cell}
      returns :float
      doc "The largest value, or 0 without values."

      examples [
        {[[%{row: "a", column: "x", value: 3}, %{row: "b", column: "x", value: 2}]], 3},
        {[[]], 0}
      ]

      body do
        Enum.find(present(cells), fn v -> Enum.all?(present(cells), fn w -> w <= v end) end) || 0
      end
    end

    helper :ticks do
      arg :cells, {:list, @cell}
      arg :zero, :boolean
      returns {:list, :float}

      doc "The ticks of the value axis: round values around the data, from 0 with `zero` or when the smallest value is near it (at most a quarter of the largest), and below 0 for a negative value."

      examples [
        {[[%{row: "a", column: "x", value: 3.9}, %{row: "b", column: "x", value: 4.6}], false],
         [3.8, 4.0, 4.2, 4.4, 4.6]},
        {[[%{row: "a", column: "x", value: 3.9}, %{row: "b", column: "x", value: 4.6}], true],
         [0.0, 2.0, 4.0, 6.0]},
        {[[%{row: "a", column: "x", value: 10}, %{row: "b", column: "x", value: 95}], false],
         [0.0, 25.0, 50.0, 75.0, 100.0]},
        {[[], false], [0.0, 0.25, 0.5, 0.75, 1.0]}
      ]

      body do
        nice_ticks(
          if(low_of(cells) >= 0 and (zero or low_of(cells) * 4 <= high_of(cells)),
            do: 0,
            else: low_of(cells)
          ),
          high_of(cells),
          5
        )
      end
    end

    helper :top do
      arg :cells, {:list, @cell}
      arg :zero, :boolean
      returns :float
      doc "The top of the axis: its last tick."
      examples [{[[%{row: "a", column: "x", value: 3}, %{row: "b", column: "x"}], false], 5}]

      body do
        list_last(ticks(cells, zero)) || 0
      end
    end

    helper :bottom do
      arg :cells, {:list, @cell}
      arg :zero, :boolean
      returns :float
      doc "The bottom of the axis: its first tick."

      examples [
        {[[%{row: "a", column: "x", value: -3}, %{row: "b", column: "x"}], false], -5},
        {[[%{row: "a", column: "x", value: 40}, %{row: "b", column: "x", value: 45}], true], 0}
      ]

      body do
        list_at(ticks(cells, zero), 0) || 0
      end
    end

    helper :x_of do
      arg :rows, {:list, @header}
      arg :row, :string
      returns :integer
      doc "The place of a group along the axis, from 0 to 1000; one group is in the middle."

      examples [
        {[[%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}], "b"], 500},
        {[[%{id: "a", label: "A"}, %{id: "b", label: "B"}], "b"], 1000},
        {[[%{id: "a", label: "A"}], "a"], 500}
      ]

      body do
        if Enum.count(rows) < 2,
          do: 500,
          else: per_mille(list_index(Enum.map(rows, fn r -> r.id end), row), Enum.count(rows) - 1)
      end
    end

    helper :y_of do
      arg :value, :float
      arg :bottom, :float
      arg :top, :float
      returns :integer
      doc "The place of a value on the axis: from 0 at the top to 400 at the bottom of the plot."
      examples [{[5, 0, 10], 200}, {[10, 0, 10], 0}, {[0, -10, 10], 200}, {[0, 0, 0], 400}]

      body do
        400 - div(per_mille(value - bottom, top - bottom) * 2, 5)
      end
    end

    helper :marks do
      arg :rows, {:list, @header}
      arg :column, :string
      arg :cells, {:list, @cell}
      arg :bottom, :float
      arg :top, :float
      returns {:list, {:map, [id: :string, x: :integer, y: :integer]}}
      doc "The points of a series in the 1000 by 400 plot, one for each value."

      examples [
        {[
           [%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}],
           "x",
           [%{row: "a", column: "x", value: 0}, %{row: "c", column: "x", value: 5}],
           0,
           10
         ], [%{id: "a", x: 0, y: 400}, %{id: "c", x: 1000, y: 200}]},
        {[[%{id: "a", label: "A"}], "x", [], 0, 10], []}
      ]

      body do
        Enum.map(Enum.filter(rows, fn r -> value_of(cells, r.id, column) != nil end), fn r ->
          %{
            id: r.id,
            x: x_of(rows, r.id),
            y: y_of(value_of(cells, r.id, column) || 0, bottom, top)
          }
        end)
      end
    end

    helper :path do
      arg :rows, {:list, @header}
      arg :marks, {:list, {:map, [id: :string, x: :integer, y: :integer]}}
      returns :string

      doc "The path of a series through its marks, in the order of the groups; a group without a value breaks the line (a gap, not a line to 0)."

      examples [
        {[
           [%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}],
           [%{id: "a", x: 0, y: 400}, %{id: "b", x: 500, y: 300}, %{id: "c", x: 1000, y: 200}]
         ], "M0 400 L500 300 L1000 200"},
        {[
           [%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}],
           [%{id: "a", x: 0, y: 400}, %{id: "c", x: 1000, y: 200}]
         ], "M0 400 M1000 200"},
        {[[%{id: "a", label: "A"}], []], ""}
      ]

      body do
        join(
          Enum.map(marks, fn mark ->
            if(
              Enum.any?(marks, fn other ->
                other.id == list_before(Enum.map(rows, fn r -> r.id end), mark.id)
              end),
              do: "L",
              else: "M"
            ) <> Integer.to_string(mark.x) <> " " <> Integer.to_string(mark.y)
          end),
          " "
        )
      end
    end

    helper :x_ticks do
      arg :rows, {:list, @header}
      returns {:list, @header}
      doc "The groups labelled on the axis: the first, then every so many, at most six."

      examples [
        {[[%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}]],
         [%{id: "a", label: "A"}, %{id: "b", label: "B"}, %{id: "c", label: "C"}]},
        {[
           [
             %{id: "a", label: "A"},
             %{id: "b", label: "B"},
             %{id: "c", label: "C"},
             %{id: "d", label: "D"},
             %{id: "e", label: "E"},
             %{id: "f", label: "F"},
             %{id: "g", label: "G"}
           ]
         ],
         [
           %{id: "a", label: "A"},
           %{id: "c", label: "C"},
           %{id: "e", label: "E"},
           %{id: "g", label: "G"}
         ]}
      ]

      body do
        Enum.filter(rows, fn r ->
          rem(list_index(Enum.map(rows, fn h -> h.id end), r.id), div(Enum.count(rows) + 5, 6)) ==
            0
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
          <span
            :for={t <- ticks(cells, zero)}
            :key={"size-" <> Integer.to_string(y_of(t, bottom(cells, zero), top(cells, zero)))}
            :part="axis_size"
          >
            <.number n={t} />
          </span>
          <span
            :for={t <- ticks(cells, zero)}
            :key={Integer.to_string(y_of(t, bottom(cells, zero), top(cells, zero)))}
            :part="axis_tick"
            style={"--_tick: " <> Integer.to_string(y_of(t, bottom(cells, zero), top(cells, zero)))}
          >
            <.number n={t} />
          </span>
        </div>
        <svg :part="plot" aria-hidden="true" viewBox="0 0 1000 400">
          <line
            :for={t <- ticks(cells, zero)}
            :key={Integer.to_string(y_of(t, bottom(cells, zero), top(cells, zero)))}
            :part="grid"
            stroke="currentColor"
            vector-effect="non-scaling-stroke"
            x1="0"
            x2="1000"
            y1={y_of(t, bottom(cells, zero), top(cells, zero))}
            y2={y_of(t, bottom(cells, zero), top(cells, zero))}
          >
          </line>
          <g
            :for={{c, i} <- Enum.with_index(column_headers)}
            :key={c.id}
            :part="series"
            data-series={rem(i, 8)}
          >
            <path
              :part="line"
              fill="none"
              stroke="currentColor"
              stroke-width="2"
              stroke-linejoin="round"
              vector-effect="non-scaling-stroke"
              d={path(
                row_headers,
                marks(row_headers, c.id, cells, bottom(cells, zero), top(cells, zero))
              )}
            >
            </path>
            <g
              :for={mark <- marks(row_headers, c.id, cells, bottom(cells, zero), top(cells, zero))}
              :key={mark.id}
              :part="point"
              data-tip={c.label <>
                " · " <>
                if(period == nil,
                  do: label_of(row_headers, mark.id),
                  else:
                    if(period == :month,
                      do: format(mark.id, :date, month: :short, year: :numeric),
                      else: format(mark.id, :date, month: :short, day: :numeric)
                    )
                ) <>
                ": " <>
                if(unit != nil,
                  do: format(value_of(cells, mark.id, c.id) || 0.0, :number) <> " " <> unit,
                  else: format(value_of(cells, mark.id, c.id) || 0.0, :number)
                )}
            >
              <a :part="point_link" href={href_of(cells, mark.id, c.id)} tabindex="-1">
                <circle :part="hit" fill="transparent" r="22" cx={mark.x} cy={mark.y}></circle>
                <circle
                  :if={rem(i, 2) == 0}
                  :part="marker"
                  fill="currentColor"
                  r="7"
                  cx={mark.x}
                  cy={mark.y}
                >
                </circle>
                <rect
                  :else
                  :part="marker"
                  fill="currentColor"
                  width="12"
                  height="12"
                  x={mark.x - 6}
                  y={mark.y - 6}
                >
                </rect>
              </a>
            </g>
          </g>
        </svg>
        <div :part="ticks" aria-hidden="true">
          <span
            :for={r <- x_ticks(row_headers)}
            :key={r.id}
            :part="tick"
            style={"--_tick: " <> Integer.to_string(x_of(row_headers, r.id))}
          >
            <.group h={r} />
          </span>
        </div>
        <ul :if={Enum.count(column_headers) > 1} :part="legend">
          <li
            :for={{c, i} <- Enum.with_index(column_headers)}
            :key={c.id}
            :part="legend_item"
            data-series={rem(i, 8)}
          >
            <svg :part="key" aria-hidden="true" viewBox="0 0 24 12">
              <line
                :part="key_line"
                stroke="currentColor"
                stroke-width="2"
                x1="0"
                x2="24"
                y1="6"
                y2="6"
              >
              </line>
              <circle :if={rem(i, 2) == 0} fill="currentColor" r="3" cx="12" cy="6"></circle>
              <rect :if={rem(i, 2) == 1} fill="currentColor" width="6" height="6" x="9" y="3"></rect>
            </svg>
            {c.label}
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
      padding-block-start: 0.5em;
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
    }

    [part~="axis"] {
      position: relative;
      min-inline-size: 2.5em;
      color: --color(neutral, contrast_muted);
      text-align: end;
      white-space: nowrap;
    }

    /* The labels of the ticks again, hidden, so that the axis is as wide as
       the widest of them. */
    [part~="axis-size"] {
      display: block;
      block-size: 0;
      overflow: hidden;
      visibility: hidden;
    }

    [part~="axis-tick"] {
      --_tick: 0;
      position: absolute;
      inset-block-start: calc(var(--_tick) / 400 * 100%);
      inset-inline-end: 0;
      line-height: 1;
      transform: translateY(-50%);
    }

    [part~="plot"] {
      display: block;
      inline-size: 100%;
      block-size: auto;
      max-block-size: 18rem;
      aspect-ratio: 5 / 2;
      overflow: visible;
      border-block-end: solid --border-width(control) --color(neutral, accent);
    }

    [part~="grid"] {
      color: --color(neutral, muted);
    }

    [part~="ticks"] {
      position: relative;
      grid-column: 2;
      block-size: 1.5em;
      color: --color(neutral, contrast_muted);
      white-space: nowrap;
    }

    [part~="tick"] {
      --_tick: 0;
      position: absolute;
      inset-inline-start: calc(var(--_tick) / 10 * 1%);
      transform: translateX(-50%);
    }

    [part~="key"] {
      inline-size: 1.5rem;
      block-size: 0.75rem;
      overflow: visible;
      color: var(--_chart-series);
      forced-color-adjust: none;
    }

    /* Each series has its own dash and marker (a circle or a square), so the
       lines differ without their colors. */
    [part~="series"]:is([data-series="1"]) [part~="line"], [part~="legend-item"]:is([data-series="1"]) [part~="key-line"] {
      stroke-dasharray: 6 3;
    }

    [part~="series"]:is([data-series="2"]) [part~="line"], [part~="legend-item"]:is([data-series="2"]) [part~="key-line"] {
      stroke-dasharray: 2 2;
    }

    [part~="series"]:is([data-series="3"]) [part~="line"], [part~="legend-item"]:is([data-series="3"]) [part~="key-line"] {
      stroke-dasharray: 8 3 2 3;
    }

    [part~="series"]:is([data-series="4"]) [part~="line"], [part~="legend-item"]:is([data-series="4"]) [part~="key-line"] {
      stroke-dasharray: 12 4;
    }

    [part~="series"]:is([data-series="5"]) [part~="line"], [part~="legend-item"]:is([data-series="5"]) [part~="key-line"] {
      stroke-dasharray: 4 4;
    }

    [part~="series"]:is([data-series="6"]) [part~="line"], [part~="legend-item"]:is([data-series="6"]) [part~="key-line"] {
      stroke-dasharray: 1 3;
    }

    [part~="series"]:is([data-series="7"]) [part~="line"], [part~="legend-item"]:is([data-series="7"]) [part~="key-line"] {
      stroke-dasharray: 8 2 2 2 2 2;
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

    [part~="point"]:hover [part~="marker"] {
      stroke: --color(neutral, surface);
      stroke-width: 3;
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
        part :line
        part :marker
        part :legend
        part :details
        text :summary, "Show data"
        text :caption, "Volume by week and style"
        text :legend_item, "IPA"
        text :tick, "Week 1"
        text :row_header, "Week 1"
        text :cell, "1,200 L"
        text :axis_tick, "0 L"
        part :grid
        part :key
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

        part :line
        no_part :legend
        text :cell, "3"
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
        text :row_link, "Week 1"
        text :cell_link, "3"
      end

      story :zero do
        description "A count: with `zero`, the axis starts at 0, though the values are close together."

        props label: "Batches by week",
              zero: true,
              row_headers: [
                %{id: "w1", label: "Week 1"},
                %{id: "w2", label: "Week 2"},
                %{id: "w3", label: "Week 3"}
              ],
              column_headers: [%{id: "count", label: "Batches"}],
              cells: [
                %{row: "w1", column: "count", value: 42.0},
                %{row: "w2", column: "count", value: 45.0},
                %{row: "w3", column: "count", value: 44.0}
              ]

        text :axis_tick, "0"
      end

      story :weeks do
        props label: "Volume by week",
              period: :week,
              row_headers: [
                %{id: "2026-11-23", label: "2026-W48"},
                %{id: "2026-11-30", label: "2026-W49"}
              ],
              column_headers: [%{id: "volume", label: "Volume"}],
              cells: [
                %{row: "2026-11-23", column: "volume", value: 1200.0},
                %{row: "2026-11-30", column: "volume", value: 1500.0}
              ]

        text :tick, "Nov 23"
        text :row_header, "Nov 23"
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
                %{row: "2026-11-01", column: "volume", value: -300.0}
              ]

        text :tick, "Oct 2026"
        text :axis_tick, "-2,000"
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

        props label: "Volumen nach Woche",
              unit: "L",
              period: :week,
              row_headers: [%{id: "2026-11-30", label: "2026-W49"}],
              column_headers: [%{id: "volume", label: "Volumen"}],
              cells: [%{row: "2026-11-30", column: "volume", value: 1200.5}]

        text :summary, "Daten anzeigen"
        text :cell, "1.200,5 L"
        text :tick, "30. Nov."
      end

      story :german_empty do
        locale "de"
        props label: "Volumen nach Woche"
        text :empty, "Keine Daten"
      end
    end
  end
end
