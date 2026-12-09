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

  @user {:map, [id: :string, name: :string, initials: :string]}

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
    Each row has an id, a label, a start and an end (ISO dates, or
    date-times: a date-time with an offset shows in `time_zone`, one
    without as written; its bar starts and ends at its times), and may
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

    A bar moves by `step` minutes, an hour (60) by default: a drag, or
    Shift and the arrow keys on it, sends `move` with its new start and
    end; the bar stays marked pending until the caller's rows come back.
    Enter or a click on a bar sends `activate`. A bar of dates moves by
    whole days (a step below a day is a day). A bar of date-times moves
    its start to a multiple of the step, counted in the local time of its
    day (minutes since midnight in `time_zone`), and keeps its length: a
    bar at 9:07 moved later by 15 minutes starts at 9:15, earlier at 9:00.
    A step of whole days moves a date-time by whole days and keeps its
    time of day. A drag moves the bar as far as the pointer moves since
    it was grabbed, to the nearest whole days (a bar of dates, or a step
    of whole days) or the multiple of the step nearest it.

    A bar's start or end moves by a step too, to a multiple of the step: a
    drag of its edge (the edge moves as far as the pointer), or Alt and the
    arrow keys on it (with Shift for the start), sends `resize` with the
    new start and end. A bar keeps at least one step (a bar of dates holds
    its last day), or does not get shorter when it is shorter.

    While a bar moves or resizes, a dashed ghost of it shows where it would
    go, and a tip by it shows the start and the end that it would get: the
    dates, and the times when the step is below a day, in the page's locale
    and hour cycle, and in `time_zone`. A move by a key or a drop also
    reads them out (a status), for assistive technology; the ghost is not
    read. A bar's label stays at the start of the shown timeline while the
    bar shows, so a bar that starts before the scrolled view keeps it.

    With `presence` on, a drag of a bar or of its edge sends `pick_up`,
    `drop_target` (the start and the end that the bar would get, none
    where it stays) and `put_down`, and the chart shows other users'
    drags: a bar in `moving` is dashed with the mover's initials (and
    `moving_label`), and does not move until they drop it; where it would
    go (`remote_drops`) shows as their dashed ghost.
    """

    controller "gantt.ts",
      emits: [:move, :resize, :pick_up, :put_down, :drop_target],
      format: true

    announce :status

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

    prop :time_zone, :string,
      doc:
        "The time zone of the rows' date-times, an IANA name; defaults to the page's (`Pyro.Locale`)."

    prop :step, :integer,
      default: 60,
      doc:
        "The minutes by which a bar moves or resizes (a drag, Shift or Alt and an arrow): an hour by default. A bar of date-times moves to a multiple of it in the local time of its day; a bar of dates moves by whole days (at least one)."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the rows load."

    prop :presence, :boolean,
      default: false,
      doc:
        "When true, the chart shows other users' drags (`moving`, `remote_drops`) and sends its own (`pick_up`, `drop_target`, `put_down`)."

    prop :moving, {:list, {:map, [id: :string, user: @user]}},
      default: [],
      doc:
        "The bars that other users drag now, each with the user (with `presence`): they do not move here until the drag ends."

    prop :moving_label, :string,
      text?: true,
      doc:
        "The text beside the mover's initials on a bar that another user drags, such as \"Moving\". Nil or empty: the initials only."

    prop :remote_drops,
         {:list, {:map, [id: :string, start: :string, end: :string, user: @user]}},
         default: [],
         doc:
           "Where the bars that other users drag would go (with `presence`): their new start and end."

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
      doc:
        "The user moved a bar by steps (`step`): its new start and end, as its own were (a day or a date-time, in the same offset)."

    event :resize,
      detail: [id: :string, start: :string, end: :string],
      doc:
        "The user moved the start or the end of a bar by steps (`step`): the detail holds its new start and end (one of them changed)."

    event :pick_up,
      detail: [id: :string],
      doc: "The user started to drag a bar or its edge (with `presence`)."

    event :put_down,
      detail: [id: :string],
      doc: "The drag of the bar ended: a drop or a cancel (with `presence`)."

    event :drop_target,
      detail: [id: :string, start: {:optional, :string}, end: {:optional, :string}],
      doc:
        "The place of the dragged bar changed: the start and the end that it would get; none where it stays (with `presence`)."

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
                 <span
                   :if={r.start != nil}
                   :part="place"
                   style={"--_offset: " <>
                     Integer.to_string(Pyro.Components.Timeline.days(start, local_day(r.start, time_zone))) <>
                     "; --_span: " <>
                     Integer.to_string(
                       Pyro.Components.Timeline.days(
                         local_day(r.start, time_zone),
                         local_day(r.end || r.start, time_zone)
                       ) + if(grapheme_count(r.end || r.start) > 10, do: 0, else: 1)
                     ) <>
                     "; --_from: " <>
                     Integer.to_string(local_minutes(r.start, time_zone)) <>
                     "; --_to: " <> Integer.to_string(local_minutes(r.end || r.start, time_zone))}
                 >
                   <button
                     :part="bar"
                     type="button"
                     data-id={r.id}
                     data-start={r.start}
                     data-end={r.end || r.start}
                     data-decoration={r.decoration}
                     data-moving={presence and Enum.any?(moving, fn mv -> mv.id == r.id end) and ""}
                     data-short={short_bar(
                       if(r.progress != nil,
                         do: r.label <> " · " <> Integer.to_string(r.progress) <> "%",
                         else: r.label
                       ),
                       Pyro.Components.Timeline.days(
                         local_day(r.start, time_zone),
                         local_day(r.end || r.start, time_zone)
                       ) + 1,
                       Pyro.Components.Timeline.day_px(zoom)
                     ) and ""}
                     :on-click={emit(:activate, id: r.id)}
                     :keys="
                       Shift+InlineEnd       -> controller(:later)          # Move a step later
                       Shift+InlineStart     -> controller(:earlier)        # Move a step earlier
                       Alt+InlineEnd         -> controller(:end_later)      # End a step later
                       Alt+InlineStart       -> controller(:end_earlier)    # End a step earlier
                       Alt+Shift+InlineStart -> controller(:start_earlier)  # Start a step earlier
                       Alt+Shift+InlineEnd   -> controller(:start_later)    # Start a step later
                     "
                   >
                     <span :part="start_handle" aria-hidden="true"></span>
                     <span :part="end_handle" aria-hidden="true"></span>
                     <span
                       :for={mv <- Enum.filter(moving, fn mv -> presence and mv.id == r.id end)}
                       :key={mv.user.id}
                       :part="mover"
                       title={mv.user.name}
                       aria-hidden="true"
                     >
                       <span :part="mover_initials">{mv.user.initials}</span>
                       <span :if={moving_label != nil and moving_label != ""} :part="mover_label">
                         {moving_label}
                       </span>
                     </span>
                     <span :part="bar_label">
                       {if r.progress != nil,
                         do: r.label <> " · " <> Integer.to_string(r.progress) <> "%",
                         else: r.label}
                     </span>
                   </button>
                   <span :part="ghost" data-id={r.id} aria-hidden="true"></span>
                   <span
                     :for={rd <- Enum.filter(remote_drops, fn rd -> presence and rd.id == r.id end)}
                     :key={rd.user.id}
                     :part="remote_ghost"
                     data-id={rd.id}
                     title={rd.user.name}
                     aria-hidden="true"
                     style={"--_offset: " <>
                       Integer.to_string(Pyro.Components.Timeline.days(start, local_day(rd.start, time_zone))) <>
                       "; --_span: " <>
                       Integer.to_string(
                         Pyro.Components.Timeline.days(
                           local_day(rd.start, time_zone),
                           local_day(rd.end, time_zone)
                         ) + if(grapheme_count(rd.end) > 10, do: 0, else: 1)
                       ) <>
                       "; --_from: " <>
                       Integer.to_string(local_minutes(rd.start, time_zone)) <>
                       "; --_to: " <> Integer.to_string(local_minutes(rd.end, time_zone)) <> ";"}
                   >
                     <span :part="remote_initials">{rd.user.initials}</span>
                   </span>
                 </span>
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

    range :range do
      event :range
      period :zoom

      presence :presence do
        move :move
        moving :moving
        drops :remote_drops
        pick_up :pick_up
        put_down :put_down
        drop_target :drop_target
        label :moving_label
      end
    end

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
            Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
            Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
            today
          ).start != ""}
        :part="scroll"
        data-start={span_of(
          range,
          Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
          Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
          today
        ).start}
        data-px={Integer.to_string(Pyro.Components.Timeline.day_px(zoom))}
        data-step={Integer.to_string(step)}
        data-time-zone={time_zone}
        data-presence={presence and ""}
        style={"--_px: " <>
          Integer.to_string(Pyro.Components.Timeline.day_px(zoom)) <>
          "; --_days: " <>
          Integer.to_string(
            Pyro.Components.Timeline.days(
              span_of(
                range,
                Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
                Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
                today
              ).start,
              span_of(
                range,
                Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
                Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
                today
              ).end
            ) + 1
          )}
        :on-pointerdown={controller(:pointer_down)}
        :on-focusout={controller(:focus_out)}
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
                      Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
                      Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
                      today
                    ).start,
                    span_of(
                      range,
                      Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
                      Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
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
                Enum.map(rows, fn r -> local_day(r.start || "", time_zone) end),
                Enum.map(rows, fn r -> local_day(r.end || r.start || "", time_zone) end),
                today
              ).start}
            />
          </div>
        </div>
        <div :part="tip" popover="manual" aria-hidden="true"></div>
        <p
          :part="status"
          data-moved={msg(:moved, name: "{name}", when: "{when}")}
          data-resized={msg(:resized, name: "{name}", when: "{when}")}
        >
        </p>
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
      /* The width of the sticky row headers, which cover the timeline's
         start. */
      --_head: calc(--size(track_name) + 2 * --space(2));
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
      box-sizing: border-box;
      inline-size: var(--_head);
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

    /* The place of a row's bar, for the bar and its ghost (the template
       sets it); no box of its own. */
    [part~="place"] {
      --_offset: 0;
      --_span: 1;
      --_from: 0;
      --_to: 0;
      display: contents;
    }

    /* A bar of dates spans its days; one of date-times starts and ends at
       its minutes in the day (`--_from` and `--_to`). */
    [part~="bar"] {
      position: absolute;
      inset-block: --space(1);
      inset-inline-start: calc((var(--_offset) + var(--_from) / 1440) * var(--_px) * 1px);
      inline-size: max(--space(1), calc((var(--_span) + (var(--_to) - var(--_from)) / 1440) * var(--_px) * 1px));
      padding: 0 --space(1);
      /* Clip, not hidden: the bar is no scroll box, so its label sticks
         in the chart's scroll. */
      overflow: clip;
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

    /* While a bar is dragged (`gantt.ts` sets its `data-dragging`), nothing
       in the chart is selected; the controller also clears the page's
       selection as the drag moves. */
    [part~="scroll"]:has([data-dragging]) {
      user-select: none;
    }

    [part~="bar"]:is([data-pending]), [part~="bar"]:is([data-dragging]) {
      opacity: 0.6;
    }

    /* Where a bar that moves or resizes would go: the bar's place, its
       start and its end moved by `--_by-start` and `--_by-end` minutes
       (`gantt.ts` sets them and `data-on`). */
    [part~="ghost"] {
      --_by-start: 0;
      --_by-end: 0;
      position: absolute;
      inset-block: --space(1);
      inset-inline-start: calc((var(--_offset) + (var(--_from) + var(--_by-start)) / 1440) * var(--_px) * 1px);
      display: none;
      box-sizing: border-box;
      inline-size: max(--space(1), calc((var(--_span) + (var(--_to) + var(--_by-end) - var(--_from) - var(--_by-start)) / 1440) * var(--_px) * 1px));
      border: dashed --border-width(strong) --color(primary, accent);
      border-radius: --radius(small);
      pointer-events: none;
    }

    [part~="ghost"]:is([data-on]) {
      display: block;
    }

    /* Other users (`presence`): a bar that they drag is dashed, with their
       initials at its end, and does not move here; their ghost shows where
       it would go, in their color. */
    [part~="bar"]:is([data-moving]) {
      outline: dashed --border-width(control) --color(info, accent);
      outline-offset: calc(-1 * --border-width(control));
      cursor: not-allowed;
    }

    [part~="bar"]:is([data-moving]) [part~="start-handle"], [part~="bar"]:is([data-moving]) [part~="end-handle"] {
      cursor: not-allowed;
    }

    [part~="mover"] {
      position: absolute;
      inset-block: 0;
      inset-inline-end: --space(1);
      z-index: 1;
      display: inline-flex;
      align-items: center;
      block-size: fit-content;
      margin-block: auto;
      border-radius: --radius(pill);
      background-color: --color(info, subtle);
      color: --color(info, contrast);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      white-space: nowrap;
    }

    [part~="mover-initials"] {
      padding-inline: --space(1);
    }

    [part~="mover-label"] {
      padding-inline-end: --space(1);
    }

    [part~="remote-ghost"] {
      position: absolute;
      inset-block: --space(1);
      inset-inline-start: calc((var(--_offset) + var(--_from) / 1440) * var(--_px) * 1px);
      display: flex;
      align-items: center;
      box-sizing: border-box;
      inline-size: max(--space(1), calc((var(--_span) + (var(--_to) - var(--_from)) / 1440) * var(--_px) * 1px));
      border: dashed --border-width(strong) --color(info, accent);
      border-radius: --radius(small);
      pointer-events: none;
    }

    [part~="remote-initials"] {
      padding-inline: --space(1);
      border-radius: --radius(pill);
      background-color: --color(info, subtle);
      color: --color(info, contrast);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
    }

    /* The edges of a bar: a drag moves its start or its end. */
    [part~="start-handle"], [part~="end-handle"] {
      position: absolute;
      inset-block: 0;
      z-index: 1;
      inline-size: --space(2);
      cursor: ew-resize;
    }

    [part~="start-handle"] {
      inset-inline-start: 0;
    }

    [part~="end-handle"] {
      inset-inline-end: 0;
    }

    /* A bar's label stays at the start of the shown timeline (after the
       sticky row headers) while the bar shows, inside the bar; a label
       longer than the bar ends with an ellipsis at the bar's end. */
    [part~="bar-label"] {
      position: sticky;
      inset-inline-start: calc(var(--_head) + --space(1));
      display: block;
      inline-size: fit-content;
      max-inline-size: 100%;
      overflow: hidden;
      text-overflow: ellipsis;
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
      max-inline-size: none;
      overflow: visible;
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

    /* The start and the end of a moving bar, in the top layer above the
       pointer or the bar (`gantt.ts`). The status says them to assistive
       technology. */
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

    [part~="status"] {
      position: absolute;
      inline-size: 1px;
      block-size: 1px;
      margin: -1px;
      padding: 0;
      overflow: hidden;
      clip-path: inset(50%);
      white-space: nowrap;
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

      message :moved, "{$name}, {$when}. Moved.",
        doc: "The status after a bar moves: its label, and its new start and end."

      message :resized, "{$name}, {$when}. Resized.",
        doc: "The status after a bar's start or end moves: its label, and its new start and end."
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
        handles [:activate, :move, :resize, :zoom]
        part :bar
        part :tick
        text :header, "Step"
      end

      # Other users drag: Ada drags Brew, which would go to Nov 9–10.
      story :presence do
        props label: "Production",
              range: %{start: "2026-11-01", end: "2026-11-30"},
              presence: true,
              moving_label: "Moving",
              moving: [%{id: "r1", user: %{id: "u1", name: "Ada", initials: "A"}}],
              remote_drops: [
                %{
                  id: "r1",
                  start: "2026-11-09",
                  end: "2026-11-10",
                  user: %{id: "u1", name: "Ada", initials: "A"}
                }
              ],
              rows: [
                %{id: "r1", label: "Brew", start: "2026-11-02", end: "2026-11-03"},
                %{
                  id: "r2",
                  label: "Ferment",
                  start: "2026-11-04",
                  end: "2026-11-18",
                  decoration: :info
                }
              ]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        handles [:activate, :move, :resize, :pick_up, :put_down, :drop_target]
        part :remote_ghost
        text :mover_initials, "A"
        text :mover_label, "Moving"
        text :remote_initials, "A"
      end

      story :hours do
        description "Bars of date-times that move and resize by an hour, the default `step`."

        props label: "Brew day",
              zoom: :day,
              range: %{start: "2026-11-02", end: "2026-11-04"},
              rows: [
                %{
                  id: "r1",
                  label: "Mash",
                  start: "2026-11-02T08:00:00",
                  end: "2026-11-02T10:00:00"
                },
                %{
                  id: "r2",
                  label: "Boil",
                  start: "2026-11-02T10:00:00",
                  end: "2026-11-02T11:00:00",
                  decoration: :info
                }
              ]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        handles [:activate, :move, :resize]
        part :bar
        part :tip
      end

      story :quarter_hours do
        description "A bar at 9:07 that moves by 15 minutes (`step: 15`): a move snaps its start to a quarter hour."

        props label: "Brew day",
              zoom: :day,
              step: 15,
              range: %{start: "2026-11-02", end: "2026-11-04"},
              rows: [
                %{
                  id: "r1",
                  label: "Mash",
                  start: "2026-11-02T09:07:00",
                  end: "2026-11-02T10:07:00"
                }
              ]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        handles [:activate, :move, :resize]
        part :bar
      end

      story :scrolled do
        description "A long bar that starts before the scrolled view keeps its label at the start of the shown timeline."

        props label: "Production",
              zoom: :day,
              range: %{start: "2026-11-01", end: "2026-12-31"},
              rows: [
                %{
                  id: "r1",
                  label: "Ferment and condition",
                  start: "2026-11-01",
                  end: "2026-12-10"
                },
                %{id: "r2", label: "Package", start: "2026-12-08", end: "2026-12-09"}
              ]

        slots col: [{[id: "name", label: "Step"], [{:arg, :label}]}]
        handles [:activate, :move, :resize, :zoom]
        part :bar_label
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
        visible text: "Tue, Nov 3 – Wed, Nov 4"

        attrs part: :ghost,
              where: [data_id: "r1"],
              data_on: true,
              style: "--_by-start: 1440; --_by-end: 1440;"
      end

      # Ferment (Nov 4–18) spans 48 to 288 px of the 480 px axis: grabbed
      # at its center (168 px), 272 px (17 days) later is 440 px.
      behavior "a drag moves a bar as far as the pointer moves, and its ghost shows the new days" do
        story :default
        drag part: :bar, where: [data_id: "r2"], to: [part: :axis], at: {0.9167, 0.5}

        attrs part: :ghost,
              where: [data_id: "r2"],
              data_on: true,
              style: "--_by-start: 24480; --_by-end: 24480;"

        attrs part: :bar, where: [data_id: "r2"], data_dragging: true

        selection ""
        visible text: "Sat, Nov 21 – Sat, Dec 5"
        drop part: :axis, at: {0.9167, 0.5}
        emitted :move, id: "r2", start: "2026-11-21", end: "2026-12-05"
        selection ""
        attrs part: :bar, where: [data_id: "r2"], data_dragging: nil
        attrs part: :ghost, where: [data_id: "r2"], data_on: nil
      end

      behavior "another user's drag shows the bar dashed and their ghost where it would go" do
        story :presence
        attrs part: :bar, where: [data_id: "r1"], data_moving: true
        attrs part: :bar, where: [data_id: "r2"], data_moving: nil

        attrs part: :remote_ghost,
              where: [data_id: "r1"],
              style: "--_offset: 8; --_span: 2; --_from: 0; --_to: 0;"
      end

      behavior "a bar that another user drags does not move, by a key or a drag" do
        story :presence
        focus part: :bar, where: [data_id: "r1"]
        press "Shift+ArrowRight"
        not_emitted :move
        press "Alt+ArrowRight"
        not_emitted :resize
        drag part: :bar, where: [data_id: "r1"], to: [part: :axis], at: {0.5, 0.5}
        not_emitted :pick_up
        attrs part: :ghost, where: [data_id: "r1"], data_on: nil
        drop part: :axis, at: {0.5, 0.5}
        not_emitted :move
      end

      behavior "a drag sends pick_up, the place it would go and put_down" do
        story :presence
        drag part: :bar, where: [data_id: "r2"], to: [part: :axis], at: {0.9167, 0.5}
        emitted :pick_up, id: "r2"
        emitted :drop_target, id: "r2", start: "2026-11-21", end: "2026-12-05"
        drop part: :axis, at: {0.9167, 0.5}
        emitted :put_down, id: "r2"
        emitted :move, id: "r2", start: "2026-11-21", end: "2026-12-05"
      end

      behavior "a drag of a bar's end shows the resized bar's ghost" do
        story :default
        drag part: :end_handle, to: [part: :axis], at: {0.125, 0.5}

        attrs part: :ghost,
              where: [data_id: "r1"],
              data_on: true,
              style: "--_by-start: 0; --_by-end: 1440;"

        drop part: :axis, at: {0.125, 0.5}
        emitted :resize, id: "r1", start: "2026-11-02", end: "2026-11-04"
      end

      behavior "the label of a bar that starts before the scrolled view stays in view" do
        story :scrolled
        focus text: "Package"
        in_view part: :bar_label
      end

      behavior "the tip of a key move hides when the focus leaves the bar" do
        story :default
        focus part: :bar
        press "Shift+ArrowRight"
        visible part: :tip
        focus text: "Days"
        not_visible part: :tip
      end

      behavior "by default, Shift and an arrow move a bar of date-times by an hour" do
        story :hours
        focus part: :bar
        press "Shift+ArrowRight"
        emitted :move, id: "r1", start: "2026-11-02T09:00:00", end: "2026-11-02T11:00:00"
        visible text: "Mon, Nov 2, 9:00 – 11:00 AM"
      end

      behavior "a key move snaps the start to a multiple of the step and keeps the length" do
        story :quarter_hours
        focus part: :bar
        press "Shift+ArrowRight"
        emitted :move, id: "r1", start: "2026-11-02T09:15:00", end: "2026-11-02T10:15:00"
        visible text: "Mon, Nov 2, 9:15 – 10:15 AM"
        press "Shift+ArrowLeft"
        emitted :move, id: "r1", start: "2026-11-02T09:00:00", end: "2026-11-02T10:00:00"
        visible text: "Mon, Nov 2, 9:00 – 10:00 AM"
      end

      behavior "a key resize snaps the moved edge to a multiple of the step" do
        story :quarter_hours
        focus part: :bar
        press "Alt+ArrowRight"
        emitted :resize, id: "r1", start: "2026-11-02T09:07:00", end: "2026-11-02T10:15:00"
        press "Alt+Shift+ArrowLeft"
        emitted :resize, id: "r1", start: "2026-11-02T09:00:00", end: "2026-11-02T10:07:00"
      end

      behavior "by default, Alt and an arrow move an end by an hour, and a bar keeps an hour" do
        story :hours
        focus part: :bar
        press "Alt+ArrowLeft"
        emitted :resize, id: "r1", start: "2026-11-02T08:00:00", end: "2026-11-02T09:00:00"
        press "ArrowDown"
        press "Alt+ArrowLeft"
        not_emitted :resize
        press "Alt+ArrowRight"
        emitted :resize, id: "r2", start: "2026-11-02T10:00:00", end: "2026-11-02T12:00:00"
      end

      behavior "Alt and an arrow move the end of a bar, with Shift its start" do
        story :default
        focus part: :bar
        press "Alt+ArrowRight"
        emitted :resize, id: "r1", start: "2026-11-02", end: "2026-11-04"
        press "Alt+Shift+ArrowLeft"
        emitted :resize, id: "r1", start: "2026-11-01", end: "2026-11-03"
      end

      behavior "a bar keeps at least one day" do
        story :default
        focus part: :bar
        press "Alt+Shift+ArrowRight"
        emitted :resize, id: "r1", start: "2026-11-03", end: "2026-11-03"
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
