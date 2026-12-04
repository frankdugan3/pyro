defmodule Pyro.Components.BarChart do
  @moduledoc "A bar chart: a measure by group, one horizontal bar for each."
  use Pyro.Component, design: "design.json"

  @point {:map,
          [
            id: :string,
            label: :string,
            value: {:optional, :float},
            href: {:optional, :string}
          ]}

  component :bar_chart do
    description "A bar chart: a measure by group, one horizontal bar for each."

    guide """
    Use a bar chart to compare one number across groups, such as the volume
    of the batches in each stage. Each item of `data` is a bar: its label,
    its value (formatted in the locale, with `unit` after it) and, with
    `href`, a link from its label, such as to the list behind the bar; a
    press on the bar opens it too. A bar shows its label and value in a
    tip on hover, and when its label's link has the focus. The longest bar is the largest value, or
    `max` when it is set; a missing or negative value has no bar.

    The chart is a table: assistive technology reads each label with its
    value, and the bars, drawn as SVG, are hidden from it. `label` names
    the table. With `loading`, a placeholder shows; with no data, a note.
    """

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the chart."
    prop :data, {:list, @point}, default: [], doc: "The bars, in order."
    prop :unit, :string, doc: "The unit after each value, such as `L`."
    prop :max, :float, doc: "The value of a full bar. Without it, the largest value."

    prop :loading, :boolean,
      default: false,
      doc: "When true, a placeholder shows instead of the bars."

    measure :data

    controller "chart.ts"

    messages do
      message :empty, "No data", doc: "The note of a chart without bars."
    end

    helper :largest do
      arg :data, {:list, @point}
      returns :float
      doc "The largest value of the bars, or 0."

      examples [
        {[[%{id: "a", label: "A", value: 3}, %{id: "b", label: "B", value: 7.5}]], 7.5},
        {[[%{id: "a", label: "A"}]], 0},
        {[[]], 0}
      ]

      body do
        Enum.find(Enum.map(data, fn x -> x.value || 0 end), fn v ->
          Enum.all?(data, fn y -> (y.value || 0) <= v end)
        end) || 0
      end
    end

    helper :amount do
      arg :value, {:optional, :float}
      returns :float
      doc "The value, or 0 without one."
      examples [{[2.5], 2.5}, {[nil], 0}]

      body do
        value || 0.0
      end
    end

    helper :bar_width do
      arg :value, {:optional, :float}
      arg :max, :float
      returns :string
      doc "The width of a bar, in percent of the track, with one decimal."

      examples [
        {[50, 200], "25.0%"},
        {[2, 3], "66.6%"},
        {[nil, 10], "0.0%"},
        {[5, 0], "0.0%"}
      ]

      body do
        Integer.to_string(div(per_mille(value || 0, max), 10)) <>
          "." <> Integer.to_string(rem(per_mille(value || 0, max), 10)) <> "%"
      end
    end

    fragment :meter,
             ~PYRO"""
             <svg :part="bar" aria-hidden="true" width="100%" height="100%">
               <rect
                 :part="fill"
                 fill="currentColor"
                 x="0"
                 y="0"
                 height="100%"
                 width={bar_width(n, max || largest(data))}
               >
               </rect>
             </svg>
             """,
             args: [n: {:optional, :float}]

    template ~PYRO"""
    <div aria-busy={loading}>
      <Pyro.Components.Skeleton :if={loading} :part="loading" shape={:list} rows={3} />
      <p :if={not loading and Enum.empty?(data)} :part="empty">{msg(:empty)}</p>
      <table :if={not loading and not Enum.empty?(data)} :part="table">
        <caption :part="caption">{label}</caption>
        <tbody>
          <tr
            :for={bar <- data}
            :key={bar.id}
            :part="row"
            data-id={bar.id}
            data-tip={bar.label <>
              ": " <>
              if(bar.value == nil,
                do: "—",
                else:
                  if(unit != nil,
                    do: format(amount(bar.value), :number) <> " " <> unit,
                    else: format(amount(bar.value), :number)
                  )
              )}
          >
            <th :part="name" scope="row">
              <a :if={bar.href != nil} :part="link" href={bar.href}>{bar.label}</a>
              <span :else :part="text">{bar.label}</span>
            </th>
            <td :part="track" data-tip-anchor="">
              <a
                :if={bar.href != nil}
                :part="bar_link"
                href={bar.href}
                tabindex="-1"
                aria-hidden="true"
              >
                <.meter n={bar.value} />
              </a>
              <.meter :else n={bar.value} />
            </td>
            <td :part="value">
              <span :if={bar.value != nil}>
                {if unit != nil,
                  do: format(amount(bar.value), :number) <> " " <> unit,
                  else: format(amount(bar.value), :number)}
              </span>
            </td>
          </tr>
        </tbody>
      </table>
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

    [part~="name"] {
      padding-inline-end: --space(3);
      color: --color(neutral, contrast);
      font-weight: --font-weight(regular);
      text-align: start;
      white-space: nowrap;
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

    [part~="track"] {
      inline-size: 100%;
      min-inline-size: --size(track_code);
      block-size: --space(5);
      padding: 0;
    }

    [part~="bar-link"] {
      display: block;
      cursor: pointer;
    }

    [part~="bar"] {
      display: block;
      inline-size: 100%;
      block-size: --space(5);
      overflow: visible;
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
    }

    [part~="fill"] {
      color: --color(primary, accent);
    }

    [part~="value"] {
      padding-inline-start: --space(3);
      color: --color(neutral, contrast);
      text-align: end;
      white-space: nowrap;
    }

    [part~="bar-link"]:hover [part~="fill"], [part~="row"]:hover [part~="fill"] {
      filter: brightness(1.12);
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
        props label: "Volume by stage",
              unit: "L",
              data: [
                %{id: "brewing", label: "Brewing", value: 1200.0},
                %{id: "fermenting", label: "Fermenting", value: 3000.5},
                %{id: "packaging", label: "Packaging", value: 800.0}
              ]

        part :table
        part :fill
        text :caption, "Volume by stage"
        text :name, "Brewing"
        text :value, "1,200 L"
        no_part :empty
      end

      story :links do
        props label: "Batches by stage",
              max: 10.0,
              data: [
                %{id: "planned", label: "Planned", value: 4.0, href: "/batches?stage=planned"},
                %{id: "dumped", label: "Dumped"}
              ]

        part :link
        part :text
        part :bar_link
        text :link, "Planned"
      end

      story :empty do
        props label: "Volume by stage", data: []
        part :empty
        no_part :table
        text :empty, "No data"
      end

      story :loading do
        props label: "Volume by stage", loading: true
        part :loading
        no_part :table
      end

      story :german do
        locale "de"

        props label: "Volumen nach Stufe",
              unit: "L",
              data: [%{id: "brewing", label: "Brauen", value: 1200.5}]

        text :value, "1.200,5 L"
      end

      story :german_empty do
        locale "de"
        props label: "Volumen nach Stufe"
        text :empty, "Keine Daten"
      end
    end
  end
end
