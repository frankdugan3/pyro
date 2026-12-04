defmodule Pyro.Components.Gantt do
  @moduledoc "A Gantt chart: a table of rows with a bar for each on a time axis."
  use Pyro.Component, design: "design.json"

  @entry {:map,
          [
            id: :string,
            label: :string,
            icon: {:optional, :icon},
            danger: {:optional, :boolean},
            disabled: {:optional, :boolean},
            href: {:optional, :string}
          ]}

  @row {:map,
        [
          id: :string,
          label: :string,
          start: {:optional, :string},
          end: {:optional, :string},
          progress: {:optional, :integer},
          decoration: {:optional, {:enum, [:neutral, :info, :success, :warning, :danger]}},
          group: {:optional, :string},
          menu: {:optional, {:list, @entry}}
        ], open: true}

  component :gantt do
    propagate [
      :color,
      :cursor,
      :font,
      :font_family,
      :font_size,
      :font_weight,
      :text_align,
      :white_space
    ]

    description "A Gantt chart: a table of rows with a bar for each on a time axis."

    guide """
    Each row has an id, a label, a start and an end (ISO dates), and may
    have a progress (0 to 100), a decoration, a group and a menu. The
    columns of the table are `col` entries, as in DataTable: an id and a
    label, and their content renders a cell, which gets the row. Groups
    (`groups`) head their rows; the caller owns `collapsed` (a group's
    toggle sends `group_toggle`), `zoom` (+ and − send `zoom`) and `range`
    (the loaded days; the rows' days without it).

    The week zoom marks the first day of each week, `week_starts_on`. A
    bar too short for its label shows the label beside it. Without rows,
    the chart shows an empty state ("No rows"), or the `empty` slot, such
    as an EmptyState with a button that adds a row. Rows without dates
    show without bars, on an axis from `today` when no row has a date.

    A bar can move: a drag, or Shift and the arrow keys on it, sends `move`
    with its new start and end; the bar stays marked pending until the
    caller's rows come back. Enter or a click on a bar sends `activate`.
    """

    controller "gantt.ts", emits: [:move]

    zoom_keys :zoom do
      items :bar
    end

    scroll_range :range do
      on :scroll
    end

    roving :bars do
      on :scroll
      items :bar
      tab_stop true
      orientation :vertical
      wrap false
    end

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the chart."
    # Whole: the axis spans every row's dates.
    collection :rows do
      doc "The rows, in order."
      shape @row
      whole true
    end

    prop :groups, {:list, {:map, [id: :string, label: :string]}},
      default: [],
      doc: "The groups of the rows, in order."

    prop :collapsed, {:list, :string}, default: [], doc: "The ids of the closed groups."

    prop :zoom, {:enum, [:day, :week, :month]},
      default: :week,
      reflect?: true,
      doc: "The scale of the axis. The caller sets it on `zoom`."

    prop :range, {:map, [start: :string, end: :string]},
      doc: "The loaded days. Without it, the rows' days."

    prop :today, :string, doc: "Today (ISO), marked on the axis."

    prop :week_starts_on, :integer,
      default: 1,
      doc:
        "The first day of the week, as `Date.day_of_week/1` (1 for Monday, 7 for Sunday): the week zoom marks it."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the rows load."

    slot :col,
      arg: @row,
      texts: [:label],
      entry: [id: :string, label: :string],
      doc:
        "A column of the table: its header is `label`, its content renders a cell, which gets the row."

    slot :empty,
      doc:
        "What shows when there are no rows, such as an EmptyState with an action. Without it, \"No rows\"."

    event :zoom, detail: [zoom: {:enum, [:day, :week, :month]}], doc: "The user zoomed in or out."
    event :activate, detail: [id: :string], doc: "The user opened a row."

    event :range,
      detail: [start: :string, end: :string],
      doc: "The user scrolled near an end: the days to load."

    event :move,
      detail: [id: :string, start: :string, end: :string],
      doc: "The user moved a bar to new days."

    event :group_toggle, detail: [id: :string], doc: "The user opened or closed a group."

    event :row_menu,
      detail: [row: :string, item: :string],
      doc: "The user chose an item of a row's menu."

    helper :span_of do
      arg :range, {:optional, {:map, [start: :string, end: :string]}}
      arg :starts, {:list, :string}
      arg :ends, {:list, :string}
      arg :today, {:optional, :string}
      returns {:map, [start: :string, end: :string]}

      doc "The first and the last day of the axis: the range, else the days of the rows (the first days and the last days, an empty string for a row without dates), else today. Empty strings when none is known."

      examples [
        {[%{start: "2026-11-01", end: "2026-11-30"}, ["2026-11-12"], ["2026-11-14"], nil],
         %{start: "2026-11-01", end: "2026-11-30"}},
        {[nil, ["2026-11-12", "", "2026-11-02"], ["2026-11-14", "", "2026-11-03"], nil],
         %{start: "2026-11-02", end: "2026-11-14"}},
        {[nil, [""], [""], "2026-11-12"], %{start: "2026-11-12", end: "2026-11-12"}},
        {[nil, [], [], nil], %{start: "", end: ""}}
      ]

      # `date_min` and `date_max` skip no day, so the empty ones go first.
      body do
        if range != nil,
          do: range,
          else:
            if(Enum.any?(starts, fn d -> d != "" end),
              do: %{
                start: date_min(Enum.filter(starts, fn d -> d != "" end)),
                end: date_max(Enum.filter(ends, fn d -> d != "" end))
              },
              else: if(today != nil, do: %{start: today, end: today}, else: %{start: "", end: ""})
            )
      end
    end

    helper :short_bar do
      arg :label, :string
      arg :span, :integer
      arg :px, :integer
      returns :boolean

      doc "Whether a bar of `span` days, `px` wide each, is too short for its label: a label takes 7 px a character and 16 more."

      examples [{["Brew", 2, 16], true}, {["Brew", 4, 16], false}]

      body do: grapheme_count(label) * 7 + 16 > span * px
    end

    fragment :line,
             ~PYRO"""
             <div
               :for={r <- lines}
               :key={r.id}
               :part="row"
               role="row"
               data-id={r.id}
             >
               <span :for={c <- col} :key={c.id} :part="cell" role="cell">
                 <:slot name="col" entry={c} arg={r}>{r.label}</:slot>
               </span>
               <span :part="track" role="cell">
                 <button
                   :if={r.start != nil}
                   :part="bar"
                   type="button"
                   data-id={r.id}
                   data-start={r.start}
                   data-end={r.end || r.start}
                   style={"--_offset: " <>
                     Integer.to_string(Pyro.Components.Timeline.days(start, r.start)) <>
                     "; --_span: " <>
                     Integer.to_string(Pyro.Components.Timeline.days(r.start, r.end || r.start) + 1)}
                   data-decoration={r.decoration}
                   data-short={short_bar(
                     if(r.progress != nil,
                       do: r.label <> " · " <> Integer.to_string(r.progress) <> "%",
                       else: r.label
                     ),
                     Pyro.Components.Timeline.days(r.start, r.end || r.start) + 1,
                     Pyro.Components.Timeline.day_px(zoom)
                   ) and ""}
                   :on-click={emit(:activate, id: r.id)}
                   :keys="
                     Shift+InlineEnd   -> controller(:later)    # Move a day later
                     Shift+InlineStart -> controller(:earlier)  # Move a day earlier
                   "
                 >
                   <span :part="bar_label">
                     {if r.progress != nil,
                       do: r.label <> " · " <> Integer.to_string(r.progress) <> "%",
                       else: r.label}
                   </span>
                 </button>
               </span>
               <span :if={not Enum.empty?(r.menu || [])} :part="row_menu" role="cell">
                 <Pyro.Components.Menu
                   id={id_of(:row_menu) <> "-" <> r.id}
                   icon_only
                   size={:sm}
                   label={msg(:actions, name: r.label)}
                   :on-select={emit(:row_menu, row: r.id, item: detail(:id))}
                 >
                   <Pyro.Components.MenuItem
                     :for={entry <- r.menu || []}
                     :key={entry.id}
                     value={entry.id}
                     icon={entry.icon}
                     danger={entry.danger == true}
                     disabled={entry.disabled == true}
                     href={entry.href}
                   >
                     {entry.label}
                   </Pyro.Components.MenuItem>
                 </Pyro.Components.Menu>
               </span>
             </div>
             """,
             args: [lines: {:list, @row}, start: :string]

    range :range, event: :range, period: :zoom

    template ~PYRO"""
    <section aria-label={label} aria-busy={busy}>
      <div :part="toolbar" role="group" aria-label={msg(:zoom)}>
        <Pyro.Components.Button
          label={msg(:days)}
          size={:sm}
          variant={if zoom == :day, do: :solid, else: :ghost}
          pressed={zoom == :day}
          :on-click={emit(:zoom, zoom: :day)}
        />
        <Pyro.Components.Button
          label={msg(:weeks)}
          size={:sm}
          variant={if zoom == :week, do: :solid, else: :ghost}
          pressed={zoom == :week}
          :on-click={emit(:zoom, zoom: :week)}
        />
        <Pyro.Components.Button
          label={msg(:months)}
          size={:sm}
          variant={if zoom == :month, do: :solid, else: :ghost}
          pressed={zoom == :month}
          :on-click={emit(:zoom, zoom: :month)}
        />
      </div>
      <div :if={busy} :part="busy" aria-hidden="true"><span :part="busy_bar"></span></div>
      <div :if={Enum.empty?(rows)} :part="empty">
        <:slot name="empty">
          <Pyro.Components.EmptyState icon="gantt" title={msg(:no_rows)} />
        </:slot>
      </div>
      <div
        :if={not Enum.empty?(rows) and
          span_of(
            range,
            Enum.map(rows, fn r -> r.start || "" end),
            Enum.map(rows, fn r -> r.end || r.start || "" end),
            today
          ).start != ""}
        :part="scroll"
        data-start={span_of(
          range,
          Enum.map(rows, fn r -> r.start || "" end),
          Enum.map(rows, fn r -> r.end || r.start || "" end),
          today
        ).start}
        data-px={Integer.to_string(Pyro.Components.Timeline.day_px(zoom))}
        style={"--_px: " <>
          Integer.to_string(Pyro.Components.Timeline.day_px(zoom)) <>
          "; --_days: " <>
          Integer.to_string(
            Pyro.Components.Timeline.days(
              span_of(
                range,
                Enum.map(rows, fn r -> r.start || "" end),
                Enum.map(rows, fn r -> r.end || r.start || "" end),
                today
              ).start,
              span_of(
                range,
                Enum.map(rows, fn r -> r.start || "" end),
                Enum.map(rows, fn r -> r.end || r.start || "" end),
                today
              ).end
            ) + 1
          )}
        :on-pointerdown={controller(:pointer_down)}
      >
        <div :part="table" role="table" aria-label={label}>
          <div :part="head" role="row">
            <span :for={c <- col} :key={c.id} :part="header" role="columnheader">{c.label}</span>
            <span :part="axis" role="columnheader">
              <span :sr-only>{msg(:dates)}</span>
              <span
                :for={t <-
                  Pyro.Components.Timeline.ticks(
                    span_of(
                      range,
                      Enum.map(rows, fn r -> r.start || "" end),
                      Enum.map(rows, fn r -> r.end || r.start || "" end),
                      today
                    ).start,
                    span_of(
                      range,
                      Enum.map(rows, fn r -> r.start || "" end),
                      Enum.map(rows, fn r -> r.end || r.start || "" end),
                      today
                    ).end,
                    zoom,
                    week_starts_on
                  )}
                :key={t.day}
                :part="tick"
                aria-hidden="true"
                style={"--_offset: " <> Integer.to_string(t.offset)}
              >
                {if zoom == :month,
                  do: format(t.day, :date, month: :long, year: :numeric),
                  else: format(t.day, :date, month: :short, day: :numeric)}
              </span>
            </span>
          </div>
          <div
            :for={g <- [%{id: "", label: ""}] ++ groups}
            :key={g.id}
            :part="group"
            role="rowgroup"
            data-id={g.id}
          >
            <div :if={g.id != ""} :part="group_head" role="row">
              <span :part="group_cell" role="cell">
                <button
                  :part="group_toggle"
                  type="button"
                  aria-expanded={not Enum.any?(collapsed, fn x -> x == g.id end)}
                  :on-click={emit(:group_toggle, id: g.id)}
                >
                  <Pyro.Components.Icon :part="group_chevron" name="chevron-down" size={:sm} />
                  {g.label}
                </button>
              </span>
            </div>
            <.line
              :if={not Enum.any?(collapsed, fn x -> x == g.id end)}
              lines={Enum.filter(rows, fn r -> (r.group || "") == g.id end)}
              start={span_of(
                range,
                Enum.map(rows, fn r -> r.start || "" end),
                Enum.map(rows, fn r -> r.end || r.start || "" end),
                today
              ).start}
            />
          </div>
        </div>
      </div>
    </section>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: grid;
      gap: --space(3);
    }

    [part~="toolbar"] {
      display: flex;
      gap: --space(1);
    }

    [part~="busy"] {
      position: absolute;
      inset-inline: 0;
      block-size: --border-width(strong);
      overflow: hidden;
    }

    [part~="busy-bar"] {
      position: absolute;
      inset-block: 0;
      inline-size: 30%;
      background-color: --color(primary, accent);
      animation: gantt-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes gantt-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="empty"] {
      border: dashed --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
    }

    /* The px of a day and the days of the axis (the template sets them). */
    [part~="scroll"] {
      --_px: 16;
      --_days: 1;
      overflow-x: auto;
      scrollbar-width: thin;
      scrollbar-color: --color(neutral, accent) transparent;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
    }

    /* WebKit has no `scrollbar-width`: a thin bar in the same colors. */
    [part~="scroll"]::-webkit-scrollbar {
      block-size: --space(2);
      inline-size: --space(2);
    }

    [part~="scroll"]::-webkit-scrollbar-track {
      background-color: transparent;
    }

    [part~="scroll"]::-webkit-scrollbar-thumb {
      border-radius: --radius(pill);
      background-color: --color(neutral, accent);
    }

    [part~="table"] {
      display: grid;
      min-inline-size: max-content;
    }

    [part~="head"], [part~="row"], [part~="group-head"] {
      display: flex;
      align-items: stretch;
      min-block-size: --size(control);
      border-block-end: solid --border-width(control) --color(neutral, muted);
    }

    [part~="header"], [part~="cell"], [part~="group-cell"] {
      position: sticky;
      inset-inline-start: 0;
      z-index: 1;
      display: flex;
      flex: none;
      align-items: center;
      inline-size: --size(track_name);
      padding-inline: --space(2);
      background-color: --color(neutral, surface);
      white-space: nowrap;
    }

    [part~="header"] {
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
    }

    [part~="group-cell"] {
      inline-size: auto;
      background-color: --color(neutral, subtle);
    }

    [part~="group-toggle"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      padding: 0;
      border: 0;
      background-color: transparent;
      color: inherit;
      font: inherit;
      font-weight: --font-weight(strong);
      cursor: pointer;
    }

    [part~="group-toggle"]:is([aria-expanded="false"]) [part~="group-chevron"] {
      rotate: -90deg;
    }

    [part~="group-chevron"] {
      display: inline-flex;
    }

    /* The ticks and the bars are placed by their days (`--_offset` and
       `--_span`, from the template). */
    [part~="axis"], [part~="track"] {
      position: relative;
      flex: none;
      inline-size: calc(var(--_days) * var(--_px) * 1px);
    }

    [part~="tick"] {
      --_offset: 0;
      position: absolute;
      inset-inline-start: calc(var(--_offset) * var(--_px) * 1px);
      inset-block: 0;
      display: flex;
      align-items: center;
      padding-inline-start: --space(1);
      border-inline-start: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      white-space: nowrap;
    }

    [part~="bar"] {
      --_offset: 0;
      --_span: 1;
      position: absolute;
      inset-block: --space(1);
      inset-inline-start: calc(var(--_offset) * var(--_px) * 1px);
      inline-size: calc(max(1, var(--_span)) * var(--_px) * 1px);
      padding: 0 --space(1);
      overflow: hidden;
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
      font: inherit;
      font-size: --font-size(small);
      text-align: start;
      white-space: nowrap;
      cursor: grab;
      touch-action: none;

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="bar"]:is([data-pending]) {
      opacity: 0.6;
    }

    /* A bar too short for its label: the label sits beside it. */
    [part~="bar"]:is([data-short]) {
      overflow: visible;
    }

    [part~="bar"]:is([data-short]) [part~="bar-label"] {
      position: absolute;
      inset-block: 0;
      inset-inline-start: calc(100% + --space(1));
      display: flex;
      align-items: center;
      color: --color(neutral, contrast);
      pointer-events: none;
    }

    [part~="bar"]:is([data-decoration="info"]) {
      background-color: --color(info, subtle);
      color: --color(info, contrast);
    }

    [part~="bar"]:is([data-decoration="success"]) {
      background-color: --color(success, subtle);
      color: --color(success, contrast);
    }

    [part~="bar"]:is([data-decoration="warning"]) {
      background-color: --color(warning, subtle);
      color: --color(warning, contrast);
    }

    [part~="bar"]:is([data-decoration="danger"]) {
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    [part~="row-menu"] {
      position: sticky;
      inset-inline-end: 0;
      display: flex;
      align-items: center;
      background-color: --color(neutral, surface);
    }
    """

    messages do
      message :zoom, "Zoom", doc: "The accessible name of the zoom choice."
      message :days, "Days", doc: "The day zoom."
      message :weeks, "Weeks", doc: "The week zoom."
      message :months, "Months", doc: "The month zoom."
      message :dates, "Dates", doc: "The header of the bars."
      message :no_rows, "No rows", doc: "The title of the empty state of a chart without rows."
      message :actions, "Actions for {$name}", doc: "The accessible name of the menu of a row."
    end

    stories do
      story :default do
        props label: "Production",
              range: %{start: "2026-11-01", end: "2026-11-30"},
              rows: [
                %{id: "r1", label: "Brew", start: "2026-11-02", end: "2026-11-03", progress: 100},
                %{
                  id: "r2",
                  label: "Ferment",
                  start: "2026-11-04",
                  end: "2026-11-18",
                  decoration: :info
                }
              ]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        handles [:activate, :move, :zoom]
        part :bar
        part :tick
        text :header, "Step"
      end

      story :grouped do
        props label: "Production",
              groups: [%{id: "g1", label: "Batch 41"}, %{id: "g2", label: "Batch 42"}],
              collapsed: ["g2"],
              rows: [
                %{id: "r1", label: "Brew", start: "2026-11-02", end: "2026-11-03", group: "g1"},
                %{id: "r2", label: "Brew", start: "2026-11-09", end: "2026-11-10", group: "g2"},
                %{id: "r3", label: "Bottle", group: "g1"}
              ]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        handles [:group_toggle, :activate]
        part :group_toggle
      end

      story :sunday_weeks do
        props label: "Production",
              week_starts_on: 7,
              range: %{start: "2026-11-01", end: "2026-11-21"},
              rows: [%{id: "r1", label: "Ferment", start: "2026-11-02", end: "2026-11-12"}]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        text :tick, "Nov 1"
        part :bar_label
      end

      story :empty do
        description "No rows in the loaded days: the empty state, and no axis."
        props label: "Production", range: %{start: "2026-11-01", end: "2026-11-30"}, rows: []
        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        text :empty, "No rows"
        renders Pyro.Components.EmptyState
        no_part :scroll
        no_part :table
      end

      story :empty_slot do
        description "The caller's empty state, with a button that adds a row."
        props label: "Production", rows: []

        slots empty: [
                {Pyro.Components.EmptyState, [title: "Nothing planned", icon: "calendar"],
                 [actions: [{Pyro.Components.Button, label: "Plan a brew"}]]}
              ]

        part :empty
        renders Pyro.Components.Button
        no_part :scroll
      end

      story :undated do
        description "Rows without dates: the table shows them without bars, on an axis from today."
        props label: "Production", today: "2026-11-12", rows: [%{id: "r1", label: "Bottle"}]
        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        part :scroll
        part :row
        no_part :bar
        no_part :empty
      end

      story :german do
        locale "de"
        props label: "Produktion", rows: []
        text :empty, "Keine Zeilen"
      end
    end

    conformance do
      behavior "Shift and an arrow move a bar by a day" do
        story :default
        focus part: :bar
        press "Shift+ArrowRight"
        emitted :move, id: "r1", start: "2026-11-03", end: "2026-11-04"
      end

      behavior "a bar too short for its label shows the label beside it" do
        story :default
        attrs part: :bar, data_short: true
        visible text: "Brew · 100%"
      end

      behavior "+ zooms in" do
        story :default
        focus part: :bar
        press "+"
        emitted :zoom, zoom: "day"
      end

      behavior "a group's toggle sends group_toggle" do
        story :grouped
        click part: :group_toggle
        emitted :group_toggle, id: "g1"
      end
    end
  end
end
