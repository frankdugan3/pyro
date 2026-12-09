defmodule Pyro.Components.Metric do
  @moduledoc "A number of a dashboard: a value with its label, its trend against a previous period, a target and thresholds."
  use Pyro.Component, design: "design.json"

  component :metric do
    propagate [:color, :cursor, :font_size, :font_weight, :font_variant_numeric, :line_height]

    description "A number of a dashboard: a value with its label, its trend against a previous period, a target and thresholds."

    guide """
    Use a metric for one number that a dashboard shows at a glance, such as
    the late batches or the volume brewed this month. `label` names it and
    `value` is the number, formatted in the locale, with `unit` after it;
    without a value it shows a dash, and with `loading` a placeholder.

    With `previous`, the value of the period before, the metric shows the
    trend: the change in percent, up or down, and `trend_label` names the
    period ("vs. last month"). The trend is good when it goes up, unless
    `higher_is_better` is false. `target` shows the value to reach.
    `warning_at` and `danger_at` decorate the metric once the value reaches
    them, such as late batches over 3. With `href`, the whole metric is a
    link, such as to the filtered list behind the number. The `chart` slot
    shows a small chart at the bottom, such as a sparkline of the last weeks.

    `icon` shows an icon that fills a square tile at the end side, at the
    full height of the metric (up to a limit, past which the tile is
    centered), in the color of the metric's level. `action` names what to
    do about the number ("Review", "Reorder"): once the value reaches a
    threshold, it shows as a badge in the level's color, under the value.
    It is not a link of its own: with `href`, the whole metric, badge
    included, is the one link.
    """

    prop :label, :string, text?: true, required?: true, doc: "What the number is."
    prop :value, :float, doc: "The number. Without it, a dash."
    prop :unit, :string, doc: "The unit after the value, such as `L`."

    prop :previous, :float,
      doc: "The value of the previous period: the metric shows the change from it."

    prop :trend_label, :string,
      text?: true,
      doc: "The previous period, after the change, such as `vs. last month`."

    prop :higher_is_better, :boolean,
      default: true,
      doc: "When false, a falling value is the good trend (fewer late batches)."

    prop :target, :float, doc: "The value to reach, shown under the value."

    prop :warning_at, :float, doc: "The value from which the metric shows a warning."

    prop :danger_at, :float, doc: "The value from which the metric shows a danger."
    prop :href, :string, doc: "The URL that the metric opens, such as the list behind the number."

    prop :icon, :icon,
      doc:
        "The name of an icon, filling a square tile at the end side at the full height of the metric, such as `clock` for late batches. It takes the color of the metric's level."

    prop :action, :string,
      text?: true,
      doc:
        "A call to action, such as `Review`, shown as a badge once the value reaches `warning_at` or `danger_at`. With `href`, it is part of the metric's one link."

    prop :loading, :boolean,
      default: false,
      doc: "When true, a placeholder shows instead of the value."

    slot :chart, doc: "A small chart under the value, such as a sparkline."

    navigation prop: :href
    measure :value

    messages do
      message :empty, "None", doc: "The text that assistive technology reads for no value."
      message :up, "Up {$change}", doc: "The trend of a rising value: the change in percent."
      message :down, "Down {$change}", doc: "The trend of a falling value: the change in percent."
      message :flat, "No change", doc: "The trend of a value that stayed the same."

      message :previous_period, "from the previous period",
        doc: "The previous period of the trend, when the page names none."

      message :target, "Target: {$target}", doc: "The value to reach."

      message :warning, "Warning:",
        doc: "The hidden prefix of the value once it reaches `warning_at`."

      message :danger, "Danger:",
        doc: "The hidden prefix of the value once it reaches `danger_at`."
    end

    helper :level do
      arg :value, {:optional, :float}
      arg :warning_at, {:optional, :float}
      arg :danger_at, {:optional, :float}
      returns {:optional, {:enum, [:warning, :danger]}}

      doc "The decoration of a value by its thresholds: `:danger` from `danger_at`, `:warning` from `warning_at`."

      examples [
        {[5, 3, 10], :warning},
        {[12, 3, 10], :danger},
        {[1, 3, 10], nil},
        {[nil, 3, 10], nil},
        {[4, nil, nil], nil}
      ]

      body do
        if value == nil,
          do: nil,
          else:
            if(danger_at != nil and value >= danger_at,
              do: :danger,
              else: if(warning_at == nil or value < warning_at, do: nil, else: :warning)
            )
      end
    end

    helper :direction do
      arg :value, :float
      arg :previous, :float
      returns {:enum, [:up, :down, :flat]}
      doc "Whether the value rose, fell or stayed from the previous one."
      examples [{[12, 10], :up}, {[8, 10], :down}, {[10, 10], :flat}]

      body do
        if value > previous, do: :up, else: if(value < previous, do: :down, else: :flat)
      end
    end

    fragment :content,
             ~PYRO"""
             <div :part="content">
               <span :part="head">
                 <span :part="label" id={id_of(:label)}>{label}</span>
               </span>
               <span :if={loading} :part="loading">
                 <Pyro.Components.Skeleton shape={:text} rows={1} />
               </span>
               <span :else :part="value">
                 <span :if={value != nil and level(value, warning_at, danger_at) != nil} :sr-only>
                   {if level(value, warning_at, danger_at) == :danger,
                     do: msg(:danger),
                     else: msg(:warning)}
                 </span>
                 <span :if={value != nil} :part="number">{format(value, :number)}</span>
                 <span :if={value != nil and unit != nil} :part="unit">{unit}</span>
                 <span :if={value == nil} :part="empty">
                   <span aria-hidden="true">—</span>
                   <span :sr-only>{msg(:empty)}</span>
                 </span>
               </span>
               <span
                 :if={not loading and action != nil and value != nil and
                   level(value, warning_at, danger_at) != nil}
                 :part="action"
               >
                 <span :part="action_label">{action}</span>
                 <Pyro.Components.Icon name="arrow-right" size={:sm} />
               </span>
               <span
                 :if={not loading and value != nil and previous != nil and previous != 0}
                 :part="trend"
                 data-direction={direction(value, previous)}
                 data-good={((direction(value, previous) == :up and higher_is_better) or
                               (direction(value, previous) == :down and not higher_is_better)) and ""}
                 data-bad={((direction(value, previous) == :down and higher_is_better) or
                              (direction(value, previous) == :up and not higher_is_better)) and ""}
               >
                 <span :part="trend_icon" aria-hidden="true">
                   <Pyro.Components.Icon
                     :if={direction(value, previous) == :up}
                     name="chevron-up"
                     size={:sm}
                   />
                   <Pyro.Components.Icon
                     :if={direction(value, previous) == :down}
                     name="chevron-down"
                     size={:sm}
                   />
                   <Pyro.Components.Icon :if={direction(value, previous) == :flat} name="minus" size={:sm} />
                 </span>
                 <span :part="change">
                   {if direction(value, previous) == :flat,
                     do: msg(:flat),
                     else:
                       if(direction(value, previous) == :up,
                         do:
                           msg(:up,
                             change: format(abs(value - previous) / abs(previous), :number, style: :percent)
                           ),
                         else:
                           msg(:down,
                             change: format(abs(value - previous) / abs(previous), :number, style: :percent)
                           )
                       )}
                 </span>
                 <span :part="period">{trend_label || msg(:previous_period)}</span>
               </span>
               <span :if={target != nil} :part="target">
                 {msg(:target, target: format(target, :number))}
               </span>
               <div :if={slotted?(:chart)} :part="chart"><:slot name="chart" /></div>
             </div>
             <span :if={icon != nil} :part="icon" aria-hidden="true">
               <Pyro.Components.Icon name={icon} size={:fill} />
             </span>
             """

    template ~PYRO"""
    <div role="group" aria-labelledby={id_of(:label)}>
      <a :if={href != nil} :part="body" href={href} data-level={level(value, warning_at, danger_at)}>
        <.content />
      </a>
      <div :else :part="body" data-level={level(value, warning_at, danger_at)}>
        <.content />
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: --size(track_term);
    }

    /* The content, and the icon beside it at its full height. A grid, not
       a flex row: a grid sizes its columns again once it knows the height
       of the row, so the icon's square tile takes its width from that
       height. The content keeps a column's width, so the tile cannot
       squeeze it. Without an icon there is one column and no gap. */
    [part~="body"] {
      --_metric-accent: --color(neutral, muted);
      display: grid;
      grid-template-columns: minmax(min(100%, --size(track_code)), 1fr);
      grid-auto-columns: auto;
      grid-auto-flow: column;
      gap: --space(3);
      block-size: 100%;
      padding: --space(3) --space(4);
      border: solid --border-width(control) --color(neutral, muted);
      border-inline-start: solid --border-width(strong) var(--_metric-accent);
      border-radius: --radius(container);
      outline: none;
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      text-decoration: none;
    }

    [part~="body"]:is([href]) {
      cursor: pointer;
      transition: background-color --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="body"]:is([data-level="warning"]) {
      --_metric-accent: --color(warning, accent);
    }

    [part~="body"]:is([data-level="danger"]) {
      --_metric-accent: --color(danger, accent);
    }

    [part~="content"] {
      display: grid;
      gap: --space(1);
      align-content: start;
      min-inline-size: 0;
    }

    [part~="head"] {
      display: flex;
      gap: --space(2);
      align-items: center;
    }

    [part~="label"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
    }

    /* The icon, filling a square tinted tile of the level's color on the
       end side, at the full height of the metric up to `icon_tile`, and
       centered beside a taller metric (such as one with a chart). */
    [part~="icon"] {
      display: grid;
      align-self: center;
      box-sizing: border-box;
      block-size: 100%;
      min-block-size: --size(control);
      max-block-size: --size(icon_tile);
      aspect-ratio: 1;
      padding: --space(3);
      border-radius: --radius(control);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
    }

    [part~="body"]:is([data-level="warning"]) [part~="icon"] {
      background-color: --color(warning, subtle);
      color: --color(warning, contrast);
    }

    [part~="body"]:is([data-level="danger"]) [part~="icon"] {
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    /* The call to action: a badge on a line of its own, under the value. */
    [part~="action"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      justify-self: start;
      min-block-size: --size(icon_lg);
      padding: 0 --space(2);
      border: solid --border-width(control) --color(warning, accent);
      border-radius: --radius(pill);
      background-color: --color(warning, subtle);
      color: --color(warning, contrast);
      font-size: --font-size(caption);
      font-weight: --font-weight(medium);
      line-height: 1.25;
    }

    [part~="action-label"] {
      white-space: nowrap;
    }

    [part~="body"]:is([data-level="danger"]) [part~="action"] {
      border-color: --color(danger, accent);
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    [part~="body"]:is([href]):hover [part~="action"] {
      text-decoration: underline;
    }

    [part~="value"] {
      display: flex;
      gap: --space(1);
      align-items: baseline;
      font-size: --font-size(title);
      font-weight: --font-weight(heading);
      font-variant-numeric: tabular-nums;
      line-height: 1.2;
    }

    [part~="body"]:is([data-level="warning"]) [part~="number"] {
      color: --color(warning, contrast);
    }

    [part~="body"]:is([data-level="danger"]) [part~="number"] {
      color: --color(danger, contrast);
    }

    [part~="unit"], [part~="empty"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(control);
      font-weight: --font-weight(regular);
    }

    [part~="trend"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1);
      align-items: center;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="trend"]:is([data-good]) [part~="change"], [part~="trend"]:is([data-good]) [part~="trend-icon"] {
      color: --color(success, contrast);
    }

    [part~="trend"]:is([data-bad]) [part~="change"], [part~="trend"]:is([data-bad]) [part~="trend-icon"] {
      color: --color(danger, contrast);
    }

    [part~="change"] {
      font-weight: --font-weight(medium);
    }

    [part~="target"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="chart"] {
      margin-block-start: --space(1);
    }
    """

    stories do
      story :default do
        props label: "Volume this month", value: 12_400.0, unit: "L"
        part :value
        text :label, "Volume this month"
        text :number, "12,400"
        text :unit, "L"
        no_part :trend
      end

      story :trend do
        props label: "Volume this month",
              value: 12_000.0,
              previous: 10_000.0,
              unit: "L",
              trend_label: "vs. last month",
              target: 15_000.0

        root attrs: [role: "group"]
        part :trend_icon
        text :change, "Up 20%"
        text :period, "vs. last month"
        text :target, "Target: 15,000"
      end

      story :thresholds do
        props label: "Late batches",
              value: 4.0,
              previous: 2.0,
              higher_is_better: false,
              warning_at: 1.0,
              danger_at: 5.0,
              href: "/batches?late=true"

        part :body
        text :change, "Up 100%"
        text :period, "from the previous period"
      end

      story :empty do
        props label: "Overdue cellar tasks"
        part :empty
        no_part :number
      end

      story :chart do
        props label: "Volume this month", value: 12_400.0, unit: "L"

        slots chart: [
                {Pyro.Components.Sparkline,
                 [
                   label: "Volume per week",
                   unit: "L",
                   data: [
                     %{id: "w1", label: "Week 1", value: 2800.0},
                     %{id: "w2", label: "Week 2", value: 3100.0},
                     %{id: "w3", label: "Week 3", value: 3600.0}
                   ]
                 ]}
              ]

        part :chart
      end

      story :loading do
        props label: "Late batches", loading: true
        part :loading
        no_part :value
      end

      story :german do
        locale "de"
        props label: "Volumen", value: 12_000.0, previous: 15_000.0, unit: "L", target: 20_000.0
        text :number, "12.000"
        text :change, "Minus 20 %"
        text :period, "seit dem vorigen Zeitraum"
        text :target, "Ziel: 20.000"
      end

      story :icon_action do
        props label: "Late batches",
              value: 5.0,
              icon: "clock",
              action: "Review",
              higher_is_better: false,
              warning_at: 1.0,
              danger_at: 3.0,
              href: "/batches?late=true"

        part :icon
        part :action
        text :action_label, "Review"
      end

      story :icon_calm do
        props label: "In production", value: 4.0, icon: "flask", action: "Review", warning_at: 9.0
        part :icon
        no_part :action
      end
    end
  end
end
