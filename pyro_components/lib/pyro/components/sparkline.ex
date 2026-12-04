defmodule Pyro.Components.Sparkline do
  @moduledoc "A sparkline: a small line that shows the trend of a measure, such as in a metric."
  use Pyro.Component, design: "design.json"

  @point {:map,
          [
            id: :string,
            label: :string,
            value: {:optional, :float},
            href: {:optional, :string}
          ]}

  component :sparkline do
    description "A sparkline: a small line that shows the trend of a measure, such as in a metric."

    guide """
    Use a sparkline for the trend of one number where a chart would not
    fit, such as under a metric: the volume of each of the last weeks.
    Each item of `data` is a point, in order; a point without a value has
    none. The line goes from the smallest value at the bottom to the
    largest at the top, with a dot at the last value.

    The line, drawn as SVG, is hidden from assistive technology, which
    reads a hidden text instead: `label`, then the first and the last
    value, formatted in the locale with `unit` after them. With `period`,
    the ids of the points are dates, the first day of each day, week or
    month, and the text names them.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the trend, such as `Volume per week`."

    prop :data, {:list, @point}, default: [], doc: "The points, in order."
    prop :unit, :string, doc: "The unit after each value, such as `L`."

    prop :period, {:enum, [:day, :week, :month]},
      doc: "The bucket of the dates: the ids of the points are their first days."

    measure :data

    messages do
      message :trend, "{$label}: from {$first} to {$last}",
        doc: "The hidden text of the trend: its name, the first and the last value."

      message :trend_dates, "{$label}: from {$first} ({$from}) to {$last} ({$to})",
        doc:
          "The hidden text of a trend over dates: the first and the last value, each with its date."

      message :none, "{$label}: no data", doc: "The hidden text of a trend without values."
    end

    helper :valued do
      arg :data, {:list, @point}
      returns {:list, @point}
      doc "The points with a value."

      examples [
        {[[%{id: "a", label: "A", value: 1}, %{id: "b", label: "B"}]],
         [%{id: "a", label: "A", value: 1}]}
      ]

      body do
        Enum.filter(data, fn d -> d.value != nil end)
      end
    end

    helper :last_id do
      arg :data, {:list, @point}
      returns :string
      doc "The id of the last point with a value, or an empty string."

      examples [
        {[[%{id: "a", label: "A", value: 1}, %{id: "b", label: "B"}]], "a"},
        {[[]], ""}
      ]

      body do
        list_last(Enum.map(valued(data), fn d -> d.id end)) || ""
      end
    end

    helper :high do
      arg :data, {:list, @point}
      returns :float
      doc "The largest value, or 0."
      examples [{[[%{id: "a", label: "A", value: -3}, %{id: "b", label: "B", value: -1}]], -1}]

      body do
        Enum.find(Enum.map(valued(data), fn d -> d.value || 0.0 end), fn v ->
          Enum.all?(valued(data), fn d -> (d.value || 0.0) <= v end)
        end) || 0.0
      end
    end

    helper :low do
      arg :data, {:list, @point}
      returns :float
      doc "The smallest value, or 0."
      examples [{[[%{id: "a", label: "A", value: 3}, %{id: "b", label: "B", value: 1}]], 1}]

      body do
        Enum.find(Enum.map(valued(data), fn d -> d.value || 0.0 end), fn v ->
          Enum.all?(valued(data), fn d -> (d.value || 0.0) >= v end)
        end) || 0.0
      end
    end

    helper :x_of do
      arg :data, {:list, @point}
      arg :id, :string
      returns :integer
      doc "The place of a point along the line, from 0 to 1000; one point is in the middle."

      examples [
        {[[%{id: "a", label: "A"}, %{id: "b", label: "B"}], "b"], 1000},
        {[[%{id: "a", label: "A"}], "a"], 500}
      ]

      body do
        if Enum.count(data) < 2,
          do: 500,
          else: per_mille(list_index(Enum.map(data, fn d -> d.id end), id), Enum.count(data) - 1)
      end
    end

    helper :y_of do
      arg :value, :float
      arg :low, :float
      arg :high, :float
      returns :integer

      doc "The place of a value: from 0 at the top to 250 at the bottom; the middle when all are equal."

      examples [{[5, 0, 10], 125}, {[10, 0, 10], 0}, {[0, 0, 10], 250}, {[3, 3, 3], 125}]

      body do
        if high <= low, do: 125, else: 250 - div(per_mille(value - low, high - low), 4)
      end
    end

    helper :points do
      arg :data, {:list, @point}
      returns :string
      doc "The points of the line: `x,y` for each value, in the 1000 by 250 box."

      examples [
        {[
           [
             %{id: "a", label: "A", value: 1},
             %{id: "b", label: "B"},
             %{id: "c", label: "C", value: 3}
           ]
         ], "0,250 1000,0"}
      ]

      body do
        join(
          Enum.map(valued(data), fn d ->
            Integer.to_string(x_of(data, d.id)) <>
              "," <> Integer.to_string(y_of(d.value || 0.0, low(data), high(data)))
          end),
          " "
        )
      end
    end

    fragment :summary,
             ~PYRO"""
             <span :if={first != nil and last != nil and first.value != nil and last.value != nil and
               period == nil}>
               {msg(:trend,
                 label: label,
                 first:
                   if(unit != nil,
                     do: format(first.value, :number) <> " " <> unit,
                     else: format(first.value, :number)
                   ),
                 last:
                   if(unit != nil,
                     do: format(last.value, :number) <> " " <> unit,
                     else: format(last.value, :number)
                   )
               )}
             </span>
             <span :if={first != nil and last != nil and first.value != nil and last.value != nil and
               period != nil}>
               {msg(:trend_dates,
                 label: label,
                 first:
                   if(unit != nil,
                     do: format(first.value, :number) <> " " <> unit,
                     else: format(first.value, :number)
                   ),
                 from:
                   if(period == :month,
                     do: format(first.id, :date, month: :short, year: :numeric),
                     else: format(first.id, :date, month: :short, day: :numeric)
                   ),
                 last:
                   if(unit != nil,
                     do: format(last.value, :number) <> " " <> unit,
                     else: format(last.value, :number)
                   ),
                 to:
                   if(period == :month,
                     do: format(last.id, :date, month: :short, year: :numeric),
                     else: format(last.id, :date, month: :short, day: :numeric)
                   )
               )}
             </span>
             <span :if={first == nil or last == nil}>{msg(:none, label: label)}</span>
             """,
             args: [first: {:optional, @point}, last: {:optional, @point}]

    template ~PYRO"""
    <div>
      <span :part="summary" :sr-only>
        <.summary first={list_at(valued(data), 0)} last={list_last(valued(data))} />
      </span>
      <svg :part="plot" aria-hidden="true" viewBox="0 0 1000 250">
        <polyline
          :part="line"
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          stroke-linejoin="round"
          vector-effect="non-scaling-stroke"
          points={points(data)}
        >
        </polyline>
        <circle
          :for={d <- Enum.filter(valued(data), fn point -> point.id == last_id(data) end)}
          :key={d.id}
          :part="dot"
          fill="currentColor"
          r="20"
          cx={x_of(data, d.id)}
          cy={y_of(d.value || 0.0, low(data), high(data))}
        >
        </circle>
      </svg>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="plot"] {
      display: block;
      inline-size: 100%;
      block-size: auto;
      aspect-ratio: 4 / 1;
      overflow: visible;
      color: --color(primary, accent);
    }
    """

    stories do
      story :default do
        props label: "Volume per week",
              unit: "L",
              data: [
                %{id: "w1", label: "Week 1", value: 1200.0},
                %{id: "w2", label: "Week 2", value: 900.0},
                %{id: "w3", label: "Week 3", value: 1800.5}
              ]

        part :plot
        part :line
        part :dot
        text :summary, "Volume per week: from 1,200 L to 1,800.5 L"
      end

      story :weeks do
        props label: "Batches per week",
              period: :week,
              data: [
                %{id: "2026-11-16", label: "2026-W47", value: 3.0},
                %{id: "2026-11-23", label: "2026-W48"},
                %{id: "2026-11-30", label: "2026-W49", value: 5.0}
              ]

        text :summary, "Batches per week: from 3 (Nov 16) to 5 (Nov 30)"
      end

      story :empty do
        props label: "Volume per week", data: []
        no_part :dot
        text :summary, "Volume per week: no data"
      end

      story :german do
        locale "de"

        props label: "Volumen pro Monat",
              unit: "L",
              period: :month,
              data: [
                %{id: "2026-10-01", label: "Oktober", value: 1200.5},
                %{id: "2026-11-01", label: "November", value: 900.0}
              ]

        text :summary, "Volumen pro Monat: von 1.200,5 L (Okt. 2026) auf 900 L (Nov. 2026)"
      end
    end
  end
end
