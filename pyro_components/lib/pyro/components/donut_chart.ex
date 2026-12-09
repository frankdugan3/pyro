defmodule Pyro.Components.DonutChart do
  @moduledoc "A donut chart: the parts of a whole, as segments of a ring, with the total in the middle."
  use Pyro.Component, design: "design.json"

  @point {:map,
          [
            id: :string,
            label: :string,
            value: {:optional, :float},
            href: {:optional, :string}
          ]}

  component :donut_chart do
    description "A donut chart: the parts of a whole, as segments of a ring, with the total in the middle."

    guide """
    Use a donut chart to show how a whole splits into a few parts, such as
    the batches by stage. Each item of `data` is a part: a segment of the
    ring, in order from the top, its share of the total; a missing or
    negative value has no segment. The total shows in the middle.

    Each segment shows its label, value and share in a tip on hover and on
    focus; with `href`, it is a link to the same page as its legend's, named
    by the same text. Its legend is a table, named by `label`: each part's color, label (with `href`, a
    link, such as to the list behind the part), value and share, formatted
    in the locale with `unit` after the values, and the total. With
    `loading`, a placeholder shows; with no data, a note.
    """

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the chart."
    prop :data, {:list, @point}, default: [], doc: "The parts, in order."
    prop :unit, :string, doc: "The unit after each value, such as `L`."

    prop :loading, :boolean,
      default: false,
      doc: "When true, a placeholder shows instead of the chart."

    measure :data

    controller "chart.ts"

    messages do
      message :empty, "No data", doc: "The note of a chart without parts."
      message :total, "Total", doc: "The label of the total, under the parts."
    end

    helper :parts do
      arg :data, {:list, @point}
      returns {:list, :float}
      doc "The positive value of each part, or 0."

      examples [
        {[[%{id: "a", label: "A", value: 3}, %{id: "b", label: "B", value: -1}]], [3, 0]},
        {[[%{id: "a", label: "A"}]], [0]}
      ]

      body do
        Enum.map(data, fn d -> if (d.value || 0.0) > 0, do: d.value || 0.0, else: 0.0 end)
      end
    end

    helper :stacked do
      arg :parts, {:list, :float}
      arg :i, :integer
      returns :float
      doc "The sum of the parts up to `i` (from 0)."
      examples [{[[2, 3.5, 1], 1], 5.5}, {[[2], -1], 0}, {[[2, 1], 5], 3}]

      body do
        if i < 0,
          do: 0.0,
          else: (list_at(parts, i) || 0.0) + stacked(parts, i - 1)
      end
    end

    helper :total do
      arg :data, {:list, @point}
      returns :float
      doc "The sum of the positive values."
      examples [{[[%{id: "a", label: "A", value: 3}, %{id: "b", label: "B", value: 1.5}]], 4.5}]

      body do
        stacked(parts(data), Enum.count(data) - 1)
      end
    end

    helper :units do
      arg :thousandths, :integer
      returns :string
      doc "Thousandths of the ring as hundredths with one decimal, the length of a dash."
      examples [{[250], "25.0"}, {[667], "66.7"}, {[-125], "-12.5"}, {[0], "0.0"}]

      body do
        if(thousandths < 0, do: "-", else: "") <>
          Integer.to_string(div(abs(thousandths), 10)) <>
          "." <> Integer.to_string(rem(abs(thousandths), 10))
      end
    end

    helper :dash do
      arg :data, {:list, @point}
      arg :i, :integer
      returns :string
      doc "The dash of the segment at `i`: its length, then the gap to the end of the ring."

      examples [
        {[[%{id: "a", label: "A", value: 1}, %{id: "b", label: "B", value: 3}], 1], "75.0 25.0"},
        {[[%{id: "a", label: "A"}], 0], "0.0 100.0"}
      ]

      body do
        units(
          per_mille(stacked(parts(data), i), total(data)) -
            per_mille(stacked(parts(data), i - 1), total(data))
        ) <>
          " " <>
          units(
            1000 -
              (per_mille(stacked(parts(data), i), total(data)) -
                 per_mille(stacked(parts(data), i - 1), total(data)))
          )
      end
    end

    helper :offset do
      arg :data, {:list, @point}
      arg :i, :integer
      returns :string

      doc "The dash offset of the segment at `i`: it starts where the one before ends, from the top."

      examples [
        {[[%{id: "a", label: "A", value: 1}, %{id: "b", label: "B", value: 3}], 0], "25.0"},
        {[[%{id: "a", label: "A", value: 1}, %{id: "b", label: "B", value: 3}], 1], "0.0"}
      ]

      body do
        units(250 - per_mille(stacked(parts(data), i - 1), total(data)))
      end
    end

    fragment :number,
             ~PYRO"""
             <span :if={n != nil}>
               {if unit != nil, do: format(n, :number) <> " " <> unit, else: format(n, :number)}
             </span>
             """,
             args: [n: {:optional, :float}]

    template ~PYRO"""
    <div aria-busy={loading}>
      <Pyro.Components.Skeleton :if={loading} :part="loading" shape={:list} rows={3} />
      <p :if={not loading and Enum.empty?(data)} :part="empty">{msg(:empty)}</p>
      <div :if={not loading and not Enum.empty?(data)} :part="chart">
        <div :part="ring">
          <svg :part="plot" role="group" aria-label={label} viewBox="0 0 42 42">
            <circle
              :part="hole"
              aria-hidden="true"
              fill="none"
              stroke="currentColor"
              stroke-width="6"
              cx="21"
              cy="21"
              r="15.91549"
            >
            </circle>
            <g
              :for={{d, i} <- Enum.with_index(data)}
              :key={d.id}
              :part="slice"
              data-id={d.id}
              data-tip={d.label <>
                ": " <>
                if(unit != nil,
                  do: format(d.value || 0.0, :number) <> " " <> unit,
                  else: format(d.value || 0.0, :number)
                ) <>
                if((d.value || 0.0) > 0 and total(data) > 0,
                  do: " (" <> format((d.value || 0.0) / total(data), :number, style: :percent) <> ")",
                  else: ""
                )}
            >
              <a
                :part="slice_link"
                href={d.href}
                aria-label={if d.href != nil,
                  do:
                    d.label <>
                      ": " <>
                      if(unit != nil,
                        do: format(d.value || 0.0, :number) <> " " <> unit,
                        else: format(d.value || 0.0, :number)
                      ) <>
                      if((d.value || 0.0) > 0 and total(data) > 0,
                        do: ", " <> format((d.value || 0.0) / total(data), :number, style: :percent),
                        else: ""
                      ),
                  else: nil}
                aria-hidden={if d.href == nil, do: "true", else: nil}
              >
                <circle
                  :part="segment"
                  data-series={rem(i, 8)}
                  fill="none"
                  stroke="currentColor"
                  stroke-width="6"
                  cx="21"
                  cy="21"
                  r="15.91549"
                  stroke-dasharray={dash(data, i)}
                  stroke-dashoffset={offset(data, i)}
                >
                </circle>
              </a>
            </g>
          </svg>
          <span :part="center" aria-hidden="true"><.number n={total(data)} /></span>
        </div>
        <table :part="table">
          <caption :part="caption">{label}</caption>
          <tbody>
            <tr :for={{d, i} <- Enum.with_index(data)} :key={d.id} :part="row" data-id={d.id}>
              <th :part="name" scope="row">
                <span :part="swatch" data-series={rem(i, 8)}></span>
                <a :if={d.href != nil} :part="link" href={d.href}>{d.label}</a>
                <span :else :part="text">{d.label}</span>
              </th>
              <td :part="value"><.number n={d.value} /></td>
              <td :part="share">
                <span :if={(d.value || 0.0) > 0 and total(data) > 0}>
                  {format((d.value || 0.0) / total(data), :number, style: :percent)}
                </span>
              </td>
            </tr>
          </tbody>
          <tfoot>
            <tr :part="total_row">
              <th :part="total_label" scope="row">{msg(:total)}</th>
              <td :part="total"><.number n={total(data)} /></td>
              <td></td>
            </tr>
          </tfoot>
        </table>
      </div>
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
      display: flex;
      flex-wrap: wrap;
      gap: --space(4);
      align-items: center;
    }

    [part~="ring"] {
      display: grid;
      flex: none;
      place-items: center;
      inline-size: calc(--space(16) * 2);
      block-size: calc(--space(16) * 2);
    }

    [part~="plot"], [part~="center"] {
      grid-area: 1 / 1;
    }

    [part~="plot"] {
      display: block;
      inline-size: 100%;
      block-size: 100%;
    }

    [part~="hole"] {
      color: --color(neutral, subtle);
    }

    [part~="center"] {
      color: --color(neutral, contrast);
      font-size: --font-size(control);
      font-weight: --font-weight(strong);
      font-variant-numeric: tabular-nums;
      text-align: center;
    }

    /* Beside the ring while both fit, else under it: the labels always show. */
    [part~="table"] {
      flex: 1 1 12rem;
      min-inline-size: 0;
      border-collapse: collapse;
      font-size: --font-size(small);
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

    [part~="name"], [part~="total-label"] {
      padding-block: --space(1);
      overflow-wrap: anywhere;
      color: --color(neutral, contrast);
      font-weight: --font-weight(regular);
      text-align: start;
    }

    [part~="total-label"], [part~="total"] {
      border-block-start: solid --border-width(control) --color(neutral, muted);
      font-weight: --font-weight(strong);
    }

    [part~="value"], [part~="share"], [part~="total"] {
      padding-inline-start: --space(3);
      color: --color(neutral, contrast);
      text-align: end;
      white-space: nowrap;
    }

    [part~="share"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="link"] {
      color: --color(primary, contrast);
      text-decoration: underline;
      text-underline-offset: 0.2em;

      &:focus-visible {
        border-radius: --radius(small);
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="swatch"] {
      display: inline-block;
      inline-size: --space(3);
      block-size: --space(3);
      /* With the space after it in the template, about --space(2) to the label. */
      margin-inline-end: --space(1);
      border-radius: --radius(small);
      background-color: var(--_chart-series);
      forced-color-adjust: none;
    }

    [part~="segment"] {
      color: var(--_chart-series);
      transition: stroke-width --duration(fast) --easing(standard);
    }

    [part~="slice"]:hover [part~="segment"] {
      stroke-width: 7.5;
    }

    [part~="slice-link"] {
      outline: none;
    }

    [part~="slice-link"]:is([href]) {
      cursor: pointer;
    }

    [part~="slice-link"]:focus-visible [part~="segment"] {
      filter: drop-shadow(0 0 1px --color(primary, accent));
      stroke-width: 8;
    }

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

    /* The categorical palette of the design (the roles chart_1 to chart_8):
       neighbors differ in hue and in lightness, each meets 3:1 on the surface. */
    [part~="segment"], [part~="swatch"] {
      --_chart-series: --color(chart_1, accent);
    }

    [part~="segment"]:is([data-series="1"]), [part~="swatch"]:is([data-series="1"]) {
      --_chart-series: --color(chart_2, contrast_muted);
    }

    [part~="segment"]:is([data-series="2"]), [part~="swatch"]:is([data-series="2"]) {
      --_chart-series: --color(chart_3, accent);
    }

    [part~="segment"]:is([data-series="3"]), [part~="swatch"]:is([data-series="3"]) {
      --_chart-series: --color(chart_4, contrast_muted);
    }

    [part~="segment"]:is([data-series="4"]), [part~="swatch"]:is([data-series="4"]) {
      --_chart-series: --color(chart_5, accent);
    }

    [part~="segment"]:is([data-series="5"]), [part~="swatch"]:is([data-series="5"]) {
      --_chart-series: --color(chart_6, contrast_muted);
    }

    [part~="segment"]:is([data-series="6"]), [part~="swatch"]:is([data-series="6"]) {
      --_chart-series: --color(chart_7, accent);
    }

    [part~="segment"]:is([data-series="7"]), [part~="swatch"]:is([data-series="7"]) {
      --_chart-series: --color(chart_8, contrast_muted);
    }
    """

    stories do
      story :default do
        props label: "Batches by stage",
              data: [
                %{id: "brewing", label: "Brewing", value: 3.0},
                %{id: "fermenting", label: "Fermenting", value: 5.0},
                %{id: "packaging", label: "Packaging", value: 2.0}
              ]

        part :plot
        part :segment
        part :swatch
        text :caption, "Batches by stage"
        text :center, "10"
        text :name, "Brewing"
        text :value, "3"
        text :share, "30%"
        text :total_label, "Total"
        text :total, "10"
        no_part :empty
      end

      story :links do
        props label: "Volume by stage",
              unit: "L",
              data: [
                %{id: "brewing", label: "Brewing", value: 1200.0, href: "/batches?stage=brewing"},
                %{id: "dumped", label: "Dumped"}
              ]

        part :link
        part :slice_link
        part :text
        text :link, "Brewing"
        text :center, "1,200 L"
      end

      story :empty do
        props label: "Batches by stage", data: []
        part :empty
        no_part :chart
        text :empty, "No data"
      end

      story :loading do
        props label: "Batches by stage", loading: true
        part :loading
        no_part :chart
      end

      story :german do
        locale "de"

        props label: "Volumen nach Stufe",
              unit: "L",
              data: [
                %{id: "brewing", label: "Brauen", value: 1200.5},
                %{id: "packaging", label: "Abfüllen", value: 3601.5}
              ]

        text :value, "1.200,5 L"
        text :share, "25 %"
        text :total_label, "Gesamt"
      end

      story :german_empty do
        locale "de"
        props label: "Volumen nach Stufe"
        text :empty, "Keine Daten"
      end
    end
  end
end
