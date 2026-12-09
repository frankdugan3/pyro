defmodule Pyro.Components.Calendar do
  @moduledoc "A calendar of events with a month, a week and a day view."
  use Pyro.Component, design: "design.json"

  @event {:map,
          [
            id: :string,
            title: :string,
            start: :string,
            end: {:optional, :string},
            all_day: {:optional, :boolean},
            decoration: {:optional, {:enum, [:neutral, :info, :success, :warning, :danger]}},
            label: {:optional, :string}
          ], open: true}

  @user {:map, [id: :string, name: :string, initials: :string]}

  component :calendar do
    propagate [:color, :cursor, :font, :font_family, :font_size, :text_align, :white_space]
    description "A calendar of events with a month, a week and a day view."

    guide """
    The caller owns `period` and `date`: the calendar sends `period_change`
    and `date_change`, and the caller sets the new values. Previous, Today
    and Next move by one period, and the calendar button opens a month to go
    to a date. An event has an id, a title, a start and an end (ISO dates,
    or date-times), and may be `all_day` and have a decoration and a label.
    A date-time with an offset shows in `time_zone`, one without an offset
    as written; a date-time that ends at midnight ends on the day before.
    Give the events in order of their start. A press on an event sends
    `activate` with its id. The `content` slot renders each event's content
    instead, such as a link to its record; it gets the event with the
    caller's own fields.

    `range` holds the days whose events you loaded. The shown days are
    the weeks of the month, the week or the day. When they are not all
    in `range`, the calendar sends `range` with the first and the last
    shown day. When their events load, set `range` to these days.

    The month is a grid of days: the arrow keys move between the days, Home
    and End to the start and the end of the week, Page Up and Page Down
    send `date_change` by a month. Enter opens the events of the day; so
    does "+2 more". An event that spans days shows as one bar a week. The
    week has seven columns of hours, the day one; the all-day events are
    above the hours.

    An event moves by days: a drag, or Shift and the left and right arrow
    keys on it (the same times on other days). A drag puts the event's
    start on the day under the pointer, wherever the event was grabbed. In
    the week and the day views, a timed event also moves within the day by
    `step` minutes (15 by default): its start goes to a multiple of the
    step, counted in the local time of its day (minutes since midnight in
    `time_zone`), and it keeps its length. A drag in the hours puts its
    start at the time under the pointer, the nearest multiple of the step;
    Shift and the up and down arrow keys move it by a step: an event at
    9:07 moved down starts at 9:15, up at 9:00. Each sends `move` with its
    new start and end, and the event stays marked pending until the
    caller's events come back. All-day events and the month view move by
    days only.

    While an event moves, the calendar shows where it would go: a dashed
    ghost in the shape of the event on each day of its new range (a bar
    of each week in the month, a chip in the all-day row of each day, its
    time in the hours of each day). A tip by it shows the start and the
    end that it would get: the dates, and the times of a timed event in
    the week and the day views, in the page's locale and hour cycle, and
    in `time_zone`. A move by a key or a drop also reads them out (a
    status), for assistive technology; the ghosts are not read.

    With `presence` on, a drag sends `pick_up`, `drop_target` (the start
    and the end that the event would get, none off the days) and
    `put_down`, and the calendar shows other users' drags: an event in
    `moving` is dashed with the mover's initials (and `moving_label`;
    their name is its tip), and does not move until they drop it; where
    it would go (`remote_drops`) shows as their ghost, in their color.
    """

    controller "calendar.ts",
      emits: [:range, :move, :pick_up, :put_down, :drop_target],
      format: true

    announce :status

    roving :days do
      on :month
      items :day_button
      tab_stop true
      layout {:grid, 7}
      past_edge :date_change
    end

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the calendar, such as Brews."

    prop :period, {:enum, [:day, :week, :month]},
      default: :month,
      reflect?: true,
      doc: "The period that shows. The caller sets it on `period_change`."

    prop :date, :string,
      required?: true,
      doc: "A day of the period (ISO, such as 2026-11-12). The caller sets it on `date_change`."

    prop :today, :string, doc: "Today (ISO). The Today button goes to it, and its day is marked."

    prop :range, {:map, [start: :string, end: :string]},
      doc:
        "The days whose events the caller loaded (ISO). When the shown days are not all in it, the calendar sends `range`."

    prop :week_starts_on, :integer,
      default: 1,
      doc: "The first day of the week, as `Date.day_of_week/1`: 1 for Monday, 7 for Sunday."

    prop :time_zone, :string,
      doc: "The time zone of the events, an IANA name; defaults to the page's (`Pyro.Locale`)."

    prop :step, :integer,
      default: 15,
      doc:
        "The minutes by which a timed event moves within a day, in the week and the day views (a drag in the hours, Shift and the up and down arrows): its start goes to a multiple of it in the local time of its day."

    # Whole: the days and the weeks lay out every event.
    collection :events do
      doc "The events, in order of their start."
      shape @event
      whole true
    end

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the events load."

    prop :presence, :boolean,
      default: false,
      doc:
        "When true, the calendar shows other users' drags (`moving`, `remote_drops`) and sends its own (`pick_up`, `drop_target`, `put_down`)."

    prop :moving, {:list, {:map, [id: :string, user: @user]}},
      default: [],
      doc:
        "The events that other users drag now, each with the user (with `presence`): they do not move here until the drag ends."

    prop :moving_label, :string,
      text?: true,
      doc:
        "The text beside the mover's initials on an event that another user drags, such as \"Moving\". Nil or empty: the initials only."

    prop :remote_drops,
         {:list, {:map, [id: :string, start: :string, end: :string, user: @user]}},
         default: [],
         doc:
           "Where the events that other users drag would go (with `presence`): their new start and end."

    slot :content,
      arg: @event,
      doc:
        "The content of each event, such as a link to its record. It gets the event, with the caller's own fields; the title without it. With it, an event is not a button and sends no `activate`: its content is what the user opens. It still moves, by a drag or by Shift and an arrow from its content."

    event :period_change,
      detail: [period: {:enum, [:day, :week, :month]}],
      doc: "The user chose a period."

    event :date_change, detail: [date: :string], doc: "The user went to another day."
    event :activate, detail: [id: :string], doc: "The user opened an event."

    event :move,
      detail: [id: :string, start: :string, end: :string],
      doc:
        "The user moved an event: a drag puts its start on the day under the pointer (in the hours, at the time under it, to a multiple of `step`), and Shift and the left or right arrow move it by a day, the up or down arrow a timed event in the week or the day view by `step` minutes. Its new start and end, as its own were (a day or a date-time, in the same offset). The event is marked pending until the caller's events come back."

    event :range,
      detail: [start: :string, end: :string],
      doc:
        "The shown days are not all in `range`: the first and the last shown day. Set `range` when their events load."

    event :pick_up,
      detail: [id: :string],
      doc: "The user started to drag an event (with `presence`)."

    event :put_down,
      detail: [id: :string],
      doc: "The drag of the event ended: a drop or a cancel (with `presence`)."

    event :drop_target,
      detail: [id: :string, start: {:optional, :string}, end: {:optional, :string}],
      doc:
        "The place of the dragged event changed: the start and the end that it would get; none off the days (with `presence`)."

    helper :shift do
      arg :day, :string
      arg :period, {:enum, [:day, :week, :month]}
      arg :step, :integer
      returns :string
      doc "The day one period (`step` is 1 or -1) from `day`: a month keeps the day where it can."

      examples [
        {["2026-11-12", :week, 1], "2026-11-19"},
        {["2026-11-12", :day, -1], "2026-11-11"},
        {["2026-01-31", :month, 1], "2026-02-28"},
        {["2026-03-15", :month, -1], "2026-02-15"}
      ]

      body do
        if period == :day,
          do: date_add(day, step),
          else: if(period == :week, do: date_add(day, 7 * step), else: date_add_months(day, step))
      end
    end

    helper :first_shown do
      arg :date, :string
      arg :period, {:enum, [:day, :week, :month]}
      arg :starts_on, :integer
      returns :string
      doc "The first day that the period of `date` shows: the start of the first week of a month."

      examples [
        {["2026-11-12", :month, 1], "2026-10-26"},
        {["2026-11-12", :week, 7], "2026-11-08"},
        {["2026-11-12", :day, 1], "2026-11-12"}
      ]

      body do
        if period == :day,
          do: date,
          else:
            if(period == :week,
              do: week_start(date, starts_on),
              else: week_start(month_start(date), starts_on)
            )
      end
    end

    helper :last_shown do
      arg :date, :string
      arg :period, {:enum, [:day, :week, :month]}
      arg :starts_on, :integer
      returns :string
      doc "The last day that the period of `date` shows: the end of the last week of a month."

      examples [
        {["2026-11-12", :month, 1], "2026-12-06"},
        {["2026-11-12", :week, 7], "2026-11-14"},
        {["2026-11-12", :day, 1], "2026-11-12"}
      ]

      body do
        if period == :day,
          do: date,
          else:
            if(period == :week,
              do: date_add(week_start(date, starts_on), 6),
              else: date_add(week_start(month_end(date), starts_on), 6)
            )
      end
    end

    helper :period_days do
      arg :date, :string
      arg :period, {:enum, [:day, :week, :month]}
      arg :starts_on, :integer
      returns {:list, :string}
      doc "The days of a week or a day view."

      examples [
        {["2026-11-12", :day, 1], ["2026-11-12"]},
        {["2026-11-12", :week, 1],
         [
           "2026-11-09",
           "2026-11-10",
           "2026-11-11",
           "2026-11-12",
           "2026-11-13",
           "2026-11-14",
           "2026-11-15"
         ]}
      ]

      body do
        if period == :day,
          do: [date],
          else: date_range(week_start(date, starts_on), date_add(week_start(date, starts_on), 6))
      end
    end

    helper :on_day do
      arg :from, :string
      arg :to, :string
      arg :day, :string
      returns :boolean
      doc "Whether `day` is from `from` to `to`."

      examples [
        {["2026-11-10", "2026-11-17", "2026-11-12"], true},
        {["2026-11-10", "2026-11-10", "2026-11-12"], false}
      ]

      body do: date_diff(day, from) >= 0 and date_diff(to, day) >= 0
    end

    helper :last_day do
      arg :from, :string
      arg :to, :string
      arg :stop, :integer
      returns :string
      doc "The last day of an event that ends on `to` at `stop` minutes."

      examples [
        {["2026-11-12", "2026-11-14", 0], "2026-11-13"},
        {["2026-11-12", "2026-11-12", 0], "2026-11-12"},
        {["2026-11-12", "2026-11-10", 600], "2026-11-12"}
      ]

      body do
        if stop == 0 and date_diff(to, from) > 0,
          do: date_add(to, -1),
          else: if(date_diff(to, from) < 0, do: from, else: to)
      end
    end

    helper :mover do
      arg :on, :boolean
      arg :moving, {:list, {:map, [id: :string, user: @user]}}
      arg :event_id, :string
      returns {:optional, :string}
      doc "The initials of the user who drags the event `event_id` (with presence `on`), or nil."

      examples [
        {[true, [%{id: "e1", user: %{id: "u1", name: "Ada", initials: "A"}}], "e1"], "A"},
        {[true, [%{id: "e1", user: %{id: "u1", name: "Ada", initials: "A"}}], "e2"], nil},
        {[false, [%{id: "e1", user: %{id: "u1", name: "Ada", initials: "A"}}], "e1"], nil}
      ]

      body do
        if on,
          do:
            List.first(
              Enum.map(Enum.filter(moving, fn mv -> mv.id == event_id end), fn mv ->
                mv.user.initials
              end)
            ),
          else: nil
      end
    end

    helper :week_seg do
      arg :week, :string
      arg :from, :string
      arg :to, :string
      returns {:map, [col: :integer, span: :integer]}

      doc "The days from `from` to `to` in the week that starts on `week`: the first (`col`, from 0) and how many (`span`, 0 when none)."

      examples [
        {["2026-11-09", "2026-11-10", "2026-11-17"], %{col: 1, span: 6}},
        {["2026-11-16", "2026-11-10", "2026-11-17"], %{col: 0, span: 2}},
        {["2026-11-23", "2026-11-10", "2026-11-17"], %{col: 0, span: 0}}
      ]

      body do
        %{
          col: max(date_diff(from, week), 0),
          span: max(min(date_diff(to, week), 6) - max(date_diff(from, week), 0) + 1, 0)
        }
      end
    end

    # An event, wherever it shows (the day's popover, a bar of the month,
    # the all-day row and the hours): a button, or the `content` slot's
    # content; `place` names where, `from` and `to` are its days, and `time`
    # the minutes shown before its title (-1 for none). An event that
    # another user drags shows their initials, with their name as a tip.
    fragment :event,
             ~PYRO"""
             <button
               :if={not slotted?(:content)}
               :part="event"
               type="button"
               data-place={place}
               data-id={e.id}
               data-moving={mover(presence, moving, e.id)}
               data-start={e.start}
               data-end={e.end || e.start}
               data-from={from}
               data-to={to}
               data-decoration={e.decoration}
               title={e.title}
               :on-click={emit(:activate, id: e.id)}
               :keys="
                 Shift+InlineEnd   -> controller(:later)         # Move a day later
                 Shift+InlineStart -> controller(:earlier)       # Move a day earlier
                 Shift+ArrowDown   -> controller(:step_later)    # Move a step later in the day
                 Shift+ArrowUp     -> controller(:step_earlier)  # Move a step earlier in the day
               "
             ><.mover_badge event_id={e.id} />{if time >= 0,
               do: format(time, :time) <> " " <> e.title,
               else: e.title}</button>
             <span
               :else
               :part="event"
               data-place={place}
               data-id={e.id}
               data-moving={mover(presence, moving, e.id)}
               data-start={e.start}
               data-end={e.end || e.start}
               data-from={from}
               data-to={to}
               data-decoration={e.decoration}
               title={e.title}
               :keys="
                 Shift+InlineEnd   -> controller(:later)         # Move a day later
                 Shift+InlineStart -> controller(:earlier)       # Move a day earlier
                 Shift+ArrowDown   -> controller(:step_later)    # Move a step later in the day
                 Shift+ArrowUp     -> controller(:step_earlier)  # Move a step earlier in the day
               "
             ><.mover_badge event_id={e.id} />{if time >= 0,
               do: format(time, :time) <> " ",
               else: ""}<:slot name="content" arg={e} /></span>
             """,
             args: [e: @event, place: :string, from: :string, to: :string, time: :integer]

    fragment :mover_badge,
             ~PYRO"""
             <span
               :for={mv <- Enum.filter(moving, fn mv -> presence and mv.id == event_id end)}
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
             """,
             args: [event_id: :string]

    # Where an event that the user moves would go (`calendar.ts` shows it
    # and places it): a dashed ghost in the shape of the event, on each day
    # of the new range: a bar of a week of the month (`place` "bar", `day`
    # the week's first day), a chip of the all-day row ("all-day") or the
    # time in the hours ("timed") of the day `day`.
    fragment :preview,
             ~PYRO"""
             <span
               :part="preview"
               :tag={if place == "all-day", do: "li", else: "span"}
               data-place={place}
               data-day={day}
               aria-hidden="true"
             ></span>
             """,
             args: [place: :string, day: :string]

    # Where an event that another user drags would go (`drop_id`), as the
    # user's own ghost in their color, with their initials (their name as
    # a tip); `style` places it, as `calendar.ts` places the user's own.
    fragment :remote_preview,
             ~PYRO"""
             <span
               :part="remote_preview"
               :tag={if place == "all-day", do: "li", else: "span"}
               data-place={place}
               data-id={drop_id}
               title={user.name}
               aria-hidden="true"
               style={style}
             >
               <span :part="remote_initials">{user.initials}</span>
             </span>
             """,
             args: [place: :string, drop_id: :string, user: @user, style: {:optional, :string}]

    range :range do
      event :range
      period :period
      date :date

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
    <section
      aria-label={label}
      aria-busy={busy}
      data-time-zone={time_zone || local_zone()}
      data-step={Integer.to_string(step)}
      data-today={today}
      data-start={first_shown(date, period, week_starts_on)}
      data-end={last_shown(date, period, week_starts_on)}
      data-range-start={if range != nil, do: range.start, else: nil}
      data-range-end={if range != nil, do: range.end, else: nil}
      data-presence={presence and ""}
      :on-pointerdown={controller(:pointer_down)}
      :on-focusout={controller(:focus_out)}
    >
      <div :part="toolbar">
        <div :part="nav">
          <Pyro.Components.IconButton
            :part="previous"
            icon="chevron-left"
            label={msg(:previous)}
            variant={:ghost}
            :on-click={emit(:date_change, date: shift(date, period, -1))}
          />
          <Pyro.Components.Button
            :part="today"
            label={msg(:today)}
            variant={:outline}
            size={:sm}
            disabled={today == nil}
            :on-click={emit(:date_change, date: today || date)}
          />
          <Pyro.Components.IconButton
            :part="next"
            icon="chevron-right"
            label={msg(:next)}
            variant={:ghost}
            :on-click={emit(:date_change, date: shift(date, period, 1))}
          />
        </div>
        <h2 :part="heading" aria-live="polite">
          {if period == :month,
            do: format(date, :date, month: :long, year: :numeric),
            else:
              if(period == :week,
                do:
                  format(
                    {week_start(date, week_starts_on),
                     shift(week_start(date, week_starts_on), :day, 6)},
                    :date_range
                  ),
                else:
                  format(date, :date, weekday: :short, year: :numeric, month: :short, day: :numeric)
              )}
        </h2>
        <div :part="periods" role="group" aria-label={msg(:period)}>
          <Pyro.Components.Button
            label={msg(:month)}
            size={:sm}
            variant={if period == :month, do: :solid, else: :ghost}
            pressed={period == :month}
            :on-click={emit(:period_change, period: :month)}
          />
          <Pyro.Components.Button
            label={msg(:week)}
            size={:sm}
            variant={if period == :week, do: :solid, else: :ghost}
            pressed={period == :week}
            :on-click={emit(:period_change, period: :week)}
          />
          <Pyro.Components.Button
            label={msg(:day)}
            size={:sm}
            variant={if period == :day, do: :solid, else: :ghost}
            pressed={period == :day}
            :on-click={emit(:period_change, period: :day)}
          />
        </div>
      </div>
      <div :if={busy} :part="busy" aria-hidden="true"><span :part="busy_bar"></span></div>
      <div
        :if={period == :month}
        :part="month"
        aria-label={format(date, :date, month: :long, year: :numeric)}
      >
        <div :part="weekdays" aria-hidden="true">
          <span
            :for={d <- period_days(date, :week, week_starts_on)}
            :key={d}
            :part="weekday"
          >
            <abbr :part="weekday_name" title={format(d, :date, weekday: :long)}>{format(d, :date,
              weekday: :short
            )}</abbr>
          </span>
        </div>
        <div
          :for={w <-
            month_weeks(
              date,
              week_starts_on,
              Enum.map(events, fn e ->
                %{
                  id: e.id,
                  title: e.title,
                  from: local_day(e.start, time_zone),
                  to:
                    last_day(
                      local_day(e.start, time_zone),
                      local_day(e.end || e.start, time_zone),
                      if(e.all_day == true, do: -1, else: local_minutes(e.end || e.start, time_zone))
                    ),
                  start: if(e.all_day == true, do: -1, else: local_minutes(e.start, time_zone)),
                  stop:
                    if(e.all_day == true, do: -1, else: local_minutes(e.end || e.start, time_zone)),
                  event: e
                }
              end)
            )}
          :key={w.start}
          :part="week"
        >
          <div
            :for={d <- w.days}
            :key={d.day}
            :part="day"
            data-day={d.day}
            data-outside={d.outside and ""}
            data-weekend={d.weekend and ""}
            data-today={d.day == today and ""}
            aria-current={if d.day == today, do: "date", else: nil}
          >
            <button
              :part="day_button"
              type="button"
              data-date={d.day}
              data-current={d.day == date and ""}
              popovertarget={id_of(:day_events) <> "-" <> d.day}
              aria-label={msg(:day_events, day: format(d.day, :date, style: :long), n: d.count)}
              :keys="
                PageDown       -> emit(:date_change, date: date_add_months(d.day, 1))    # Next month
                PageUp         -> emit(:date_change, date: date_add_months(d.day, -1))   # Previous month
                Shift+PageDown -> emit(:date_change, date: date_add_months(d.day, 12))   # Next year
                Shift+PageUp   -> emit(:date_change, date: date_add_months(d.day, -12))  # Previous year
              "
            >
              {format(d.day, :date, day: :numeric)}
            </button>
            <button
              :if={d.hidden > 0}
              :part="more"
              type="button"
              popovertarget={id_of(:day_events) <> "-" <> d.day}
            >
              {msg(:more, n: d.hidden)}
            </button>
            <div
              :part="day_events"
              id={id_of(:day_events) <> "-" <> d.day}
              popover="auto"
              role="dialog"
              aria-label={msg(:events_of, day: format(d.day, :date, style: :long))}
            >
              <p :part="day_events_title">
                {format(d.day, :date, weekday: :short, year: :numeric, month: :short, day: :numeric)}
              </p>
              <p :if={d.count == 0} :part="empty">{msg(:no_events)}</p>
              <ul :part="day_events_list">
                <li
                  :for={e <-
                    Enum.filter(events, fn e ->
                      on_day(
                        local_day(e.start, time_zone),
                        local_day(e.end || e.start, time_zone),
                        d.day
                      )
                    end)}
                  :key={e.id}
                  :part="day_event"
                >
                  <.event
                    e={e}
                    place="day"
                    from={local_day(e.start, time_zone)}
                    to={last_day(
                      local_day(e.start, time_zone),
                      local_day(e.end || e.start, time_zone),
                      if(e.all_day == true, do: -1, else: local_minutes(e.end || e.start, time_zone))
                    )}
                    time={if e.all_day == true, do: -1, else: local_minutes(e.start, time_zone)}
                  />
                </li>
              </ul>
            </div>
          </div>
          <div :part="bars">
            <div
              :for={s <- w.segs}
              :key={s.item.id}
              :part="bar"
              data-col={Integer.to_string(s.col + 1)}
              data-span={Integer.to_string(s.span)}
              data-lane={Integer.to_string(s.lane + 1)}
              data-before={s.before and ""}
              data-after={s.after and ""}
            >
              <.event
                e={s.item.event}
                place="bar"
                from={s.item.from}
                to={s.item.to}
                time={if s.item.from == s.item.to and s.item.start >= 0, do: s.item.start, else: -1}
              />
            </div>
            <.preview place="bar" day={w.start} />
            <.remote_preview
              :for={g <-
                Enum.filter(
                  Enum.map(remote_drops, fn r ->
                    %{
                      id: r.id,
                      user: r.user,
                      seg:
                        week_seg(
                          w.start,
                          local_day(r.start, time_zone),
                          last_day(
                            local_day(r.start, time_zone),
                            local_day(r.end, time_zone),
                            if(grapheme_count(r.end) > 10,
                              do: local_minutes(r.end, time_zone),
                              else: -1
                            )
                          )
                        ),
                      lane:
                        List.first(
                          Enum.map(Enum.filter(w.segs, fn s -> s.item.id == r.id end), fn s ->
                            s.lane
                          end)
                        ) || 0
                    }
                  end),
                  fn g -> presence and g.seg.span > 0 end
                )}
              :key={g.id}
              place="bar"
              drop_id={g.id}
              user={g.user}
              style={"--_col: " <>
                Integer.to_string(g.seg.col + 1) <>
                "; --_span: " <>
                Integer.to_string(g.seg.span) <> "; --_lane: " <> Integer.to_string(g.lane + 1) <> ";"}
            />
          </div>
        </div>
      </div>
      <div :if={period != :month} :part="timegrid">
        <div :part="columns">
          <div
            :for={c <-
              time_columns(
                period_days(date, period, week_starts_on),
                Enum.map(events, fn e ->
                  %{
                    id: e.id,
                    from: local_day(e.start, time_zone),
                    to: local_day(e.end || e.start, time_zone),
                    start: if(e.all_day == true, do: -1, else: local_minutes(e.start, time_zone)),
                    stop:
                      if(e.all_day == true, do: -1, else: local_minutes(e.end || e.start, time_zone)),
                    event: e
                  }
                end)
              )}
            :key={c.day}
            :part="column"
            data-day={c.day}
            data-today={c.day == today and ""}
          >
            <p :part="column_head">
              <span :part="column_weekday">{format(c.day, :date, weekday: :short)}</span>
              <span :part="column_date">{format(c.day, :date, day: :numeric)}</span>
            </p>
            <ul :part="all_day">
              <li
                :for={e <-
                  Enum.filter(events, fn e ->
                    e.all_day == true and
                      on_day(
                        local_day(e.start, time_zone),
                        local_day(e.end || e.start, time_zone),
                        c.day
                      )
                  end)}
                :key={e.id}
              >
                <.event
                  e={e}
                  place="all-day"
                  from={local_day(e.start, time_zone)}
                  to={local_day(e.end || e.start, time_zone)}
                  time={-1}
                />
              </li>
              <.preview place="all-day" day={c.day} />
              <.remote_preview
                :for={r <-
                  Enum.filter(remote_drops, fn r ->
                    presence and grapheme_count(r.start) <= 10 and
                      on_day(local_day(r.start, time_zone), local_day(r.end, time_zone), c.day)
                  end)}
                :key={r.id}
                place="all-day"
                drop_id={r.id}
                user={r.user}
                style={nil}
              />
            </ul>
            <div :part="hours">
              <div
                :for={t <- c.items}
                :key={t.item.id}
                :part="timed"
                style={"--_top: " <>
                  Integer.to_string(t.top) <>
                  "; --_len: " <>
                  Integer.to_string(t.len) <>
                  "; --_col: " <>
                  Integer.to_string(t.col) <> "; --_cols: " <> Integer.to_string(t.cols)}
              >
                <.event
                  e={t.item.event}
                  place="timed"
                  from={t.item.from}
                  to={t.item.to}
                  time={t.top}
                />
              </div>
              <.preview place="timed" day={c.day} />
              <.remote_preview
                :for={g <-
                  Enum.filter(
                    Enum.map(
                      Enum.filter(remote_drops, fn r -> presence and grapheme_count(r.start) > 10 end),
                      fn r ->
                        %{
                          id: r.id,
                          user: r.user,
                          top:
                            if(local_day(r.start, time_zone) == c.day,
                              do: local_minutes(r.start, time_zone),
                              else: 0
                            ),
                          stop:
                            if(local_day(r.end, time_zone) == c.day,
                              do: local_minutes(r.end, time_zone),
                              else: 1440
                            ),
                          on:
                            on_day(local_day(r.start, time_zone), local_day(r.end, time_zone), c.day)
                        }
                      end
                    ),
                    fn g -> g.on and g.stop > g.top end
                  )}
                :key={g.id}
                place="timed"
                drop_id={g.id}
                user={g.user}
                style={"--_top: " <>
                  Integer.to_string(g.top) <> "; --_len: " <> Integer.to_string(g.stop - g.top) <> ";"}
              />
              <span :if={c.day == today} :part="now" aria-hidden="true"></span>
            </div>
          </div>
        </div>
      </div>
      <div :part="tip" popover="manual" aria-hidden="true"></div>
      <p :part="status" data-moved={msg(:moved, title: "{title}", when: "{when}")}></p>
    </section>
    """

    style ~CSS"""
    :host {
      --_calendar-lane: --size(icon_lg);
      position: relative;
      display: grid;
      gap: --space(3);
    }

    [part~="toolbar"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
      align-items: center;
    }

    [part~="nav"], [part~="periods"] {
      display: flex;
      gap: --space(1);
      align-items: center;
    }

    [part~="heading"] {
      flex: 1 1 auto;
      margin: 0;
      font-size: --font-size(heading_sm);
      font-weight: --font-weight(strong);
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
      animation: calendar-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes calendar-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="month"] {
      display: grid;
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
    }

    [part~="weekdays"], [part~="week"] {
      position: relative;
      display: grid;
      grid-template-columns: repeat(7, minmax(0, 1fr));
    }

    [part~="weekday"] {
      padding: --space(1) --space(2);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      text-align: center;
    }

    [part~="weekday-name"] {
      text-decoration: none;
    }

    [part~="day"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      align-items: flex-start;
      /* The day number, three lanes of bars (with their 2px gaps) and the
         "+N more" line, each a gap apart. */
      min-block-size: calc(--size(control_sm) + 4 * var(--_calendar-lane) + 4 * --space(1) + 4px);
      padding: --space(1);
      border-block-start: solid --border-width(control) --color(neutral, muted);
      border-inline-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="day"]:is([data-outside]) {
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
    }

    [part~="day-button"] {
      min-inline-size: --size(control_sm);
      block-size: --size(control_sm);
      padding-inline: --space(1);
      border: 0;
      border-radius: --radius(pill);
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      cursor: pointer;

      &:hover {
        background-color: --color(neutral, hover);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="day"]:is([data-today]) [part~="day-button"] {
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
    }

    [part~="more"] {
      block-size: var(--_calendar-lane);
      margin-block-start: auto;
      padding: 0 --space(1);
      border: 0;
      background-color: transparent;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      cursor: pointer;
    }

    /* The bars lie over the days, in three lanes under the day numbers. */
    [part~="bars"] {
      position: absolute;
      inset: calc(--size(control_sm) + --space(2)) 0 auto;
      display: grid;
      grid-template-columns: repeat(7, minmax(0, 1fr));
      grid-auto-rows: var(--_calendar-lane);
      gap: 2px 0;
      pointer-events: none;
    }

    [part~="bar"] {
      display: flex;
      min-inline-size: 0;
      padding-inline: 2px;
      pointer-events: auto;
    }

    [part~="bar"]:is([data-col="1"]) {
      grid-column-start: 1;
    }

    [part~="bar"]:is([data-col="2"]) {
      grid-column-start: 2;
    }

    [part~="bar"]:is([data-col="3"]) {
      grid-column-start: 3;
    }

    [part~="bar"]:is([data-col="4"]) {
      grid-column-start: 4;
    }

    [part~="bar"]:is([data-col="5"]) {
      grid-column-start: 5;
    }

    [part~="bar"]:is([data-col="6"]) {
      grid-column-start: 6;
    }

    [part~="bar"]:is([data-col="7"]) {
      grid-column-start: 7;
    }

    [part~="bar"]:is([data-span="2"]) {
      grid-column-end: span 2;
    }

    [part~="bar"]:is([data-span="3"]) {
      grid-column-end: span 3;
    }

    [part~="bar"]:is([data-span="4"]) {
      grid-column-end: span 4;
    }

    [part~="bar"]:is([data-span="5"]) {
      grid-column-end: span 5;
    }

    [part~="bar"]:is([data-span="6"]) {
      grid-column-end: span 6;
    }

    [part~="bar"]:is([data-span="7"]) {
      grid-column-end: span 7;
    }

    [part~="bar"]:is([data-lane="1"]) {
      grid-row-start: 1;
    }

    [part~="bar"]:is([data-lane="2"]) {
      grid-row-start: 2;
    }

    [part~="bar"]:is([data-lane="3"]) {
      grid-row-start: 3;
    }

    [part~="event"] {
      display: flex;
      gap: --space(1);
      align-items: center;
      inline-size: 100%;
      min-inline-size: 0;
      padding: 0 --space(1);
      overflow: hidden;
      border: 0;
      border-radius: --radius(small);
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
      font: inherit;
      font-size: --font-size(caption);
      text-align: start;
      white-space: nowrap;
      cursor: pointer;
    }

    /* Moved, until the caller's events come back. */
    [part~="event"]:is([data-pending]) {
      opacity: 0.6;
    }

    /* While an event is dragged (`calendar.ts` sets its `data-dragging`),
       nothing in the days is selected; the controller also clears the
       page's selection as the drag moves. */
    [part~="month"]:has([data-dragging]), [part~="timegrid"]:has([data-dragging]) {
      user-select: none;
    }

    /* An event that is dragged, while the marks show where it would go. */
    [part~="event"]:is([data-dragging]) {
      opacity: 0.6;
      cursor: grabbing;
    }

    /* Other users (`presence`): an event that they drag is dashed, with
       their initials, and does not move here; where it would go shows as
       a ghost in their color. */
    [part~="event"]:is([data-moving]) {
      outline: dashed --border-width(control) --color(info, accent);
      outline-offset: calc(-1 * --border-width(control));
      cursor: not-allowed;
    }

    /* The mover's badge: their initials and `moving_label`, before the
       event's text, with their name as a tip; not read out (the event is
       still the event). */
    [part~="mover"] {
      display: inline-flex;
      flex: none;
      align-items: center;
      border-radius: --radius(pill);
      background-color: --color(info, subtle);
      color: --color(info, contrast);
      font-weight: --font-weight(strong);
      white-space: nowrap;
    }

    [part~="mover-initials"] {
      padding-inline: --space(1);
    }

    [part~="mover-label"] {
      padding-inline-end: --space(1);
    }

    /* Where an event would go: a ghost in the shape of the event on each
       day of its new range, dashed, not filled as an event; the user's
       own (`preview`, which `calendar.ts` shows and places) and other
       users' (`remote-preview`, in their color). In the month, a bar of
       each week, at `--_col` for `--_span` days in the lane `--_lane`; in
       the all-day row, a chip of each day; in the hours, the time of each
       day, from `--_top` for `--_len` minutes. */
    [part~="preview"], [part~="remote-preview"] {
      --_col: 1;
      --_span: 1;
      --_lane: 1;
      --_top: 0;
      --_len: 60;
      display: flex;
      align-items: center;
      box-sizing: border-box;
      margin: 0;
      padding: 1px;
      border: dashed --border-width(strong) --color(primary, accent);
      border-radius: --radius(small);
      pointer-events: none;
    }

    [part~="preview"] {
      display: none;
    }

    [part~="preview"]:is([data-on]) {
      display: flex;
    }

    [part~="remote-preview"] {
      border-color: --color(info, accent);
    }

    [part~="preview"]:is([data-place="bar"]), [part~="remote-preview"]:is([data-place="bar"]) {
      grid-row-start: var(--_lane);
      grid-column-start: var(--_col);
      grid-column-end: span var(--_span);
      margin-inline: 2px;
    }

    [part~="preview"]:is([data-place="all-day"]), [part~="remote-preview"]:is([data-place="all-day"]) {
      block-size: var(--_calendar-lane);
    }

    [part~="preview"]:is([data-place="timed"]), [part~="remote-preview"]:is([data-place="timed"]) {
      position: absolute;
      inset-inline: 1px;
      inset-block-start: calc(var(--_top) / 1440 * 100%);
      align-items: flex-start;
      block-size: calc(min(var(--_len), 1440 - var(--_top)) / 1440 * 100%);
    }

    [part~="remote-initials"] {
      display: inline-block;
      padding-inline: --space(1);
      border-radius: --radius(pill);
      background-color: --color(info, subtle);
      color: --color(info, contrast);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
    }

    [part~="event"]:is([data-decoration="info"]) {
      background-color: --color(info, subtle);
      color: --color(info, contrast);
    }

    [part~="event"]:is([data-decoration="success"]) {
      background-color: --color(success, subtle);
      color: --color(success, contrast);
    }

    [part~="event"]:is([data-decoration="warning"]) {
      background-color: --color(warning, subtle);
      color: --color(warning, contrast);
    }

    [part~="event"]:is([data-decoration="danger"]) {
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    /* The popover of a day, in the top layer. */
    [part~="day-events"] {
      inline-size: --size(menu);
      margin: auto;
      padding: --space(2);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    [part~="day-events-title"] {
      margin: 0 0 --space(2);
      font-weight: --font-weight(strong);
    }

    [part~="day-events-list"], [part~="all-day"] {
      display: grid;
      gap: --space(1);
      margin: 0;
      padding: 0;
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
    }

    [part~="columns"] {
      display: flex;
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
    }

    [part~="column"] {
      display: grid;
      flex: 1 1 0;
      grid-template-rows: auto auto 1fr;
      min-inline-size: 0;
      border-inline-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="column-head"] {
      display: flex;
      gap: --space(1);
      justify-content: center;
      margin: 0;
      padding: --space(1);
      background-color: --color(neutral, subtle);
      font-size: --font-size(caption);
    }

    [part~="column"]:is([data-today]) [part~="column-date"] {
      color: --color(primary, contrast);
      font-weight: --font-weight(strong);
    }

    /* 24 hours; the controller places each event by its minutes. */
    [part~="hours"] {
      position: relative;
      block-size: calc(--size(control_lg) * 24);
      background-image: linear-gradient(to bottom, --color(neutral, muted) 1px, transparent 1px);
      background-size: 100% calc(100% / 24);
    }

    /* A timed event's place: its minutes in the day, and its column among
       the events that overlap it (the template sets them). */
    [part~="timed"] {
      --_top: 0;
      --_len: 60;
      --_col: 0;
      --_cols: 1;
      position: absolute;
      inset-block-start: calc(var(--_top) / 1440 * 100%);
      inset-inline-start: calc(var(--_col) / var(--_cols) * 100%);
      inline-size: calc(100% / var(--_cols));
      block-size: calc(var(--_len) / 1440 * 100%);
      padding: 1px;
    }

    [part~="timed"] [part~="event"] {
      align-items: flex-start;
      block-size: 100%;
      white-space: normal;
    }

    [part~="now"] {
      position: absolute;
      inset-inline: 0;
      display: none;
      block-size: --border-width(strong);
      background-color: --color(danger, accent);
    }

    [part~="now"]:is([data-on]) {
      display: block;
    }

    /* The dot at the start of the now line. */
    [part~="now"]::before {
      position: absolute;
      inset-block-start: 50%;
      inset-inline-start: calc(-1 * --space(1));
      inline-size: --space(2);
      block-size: --space(2);
      border-radius: --radius(pill);
      background-color: --color(danger, accent);
      content: "";
      translate: 0 -50%;
    }

    /* The start and the end of a moving event, in the top layer above the
       pointer or the event (`calendar.ts`). The status says them to
       assistive technology. */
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
      message :previous, "Previous", doc: "The button that goes one period back."
      message :next, "Next", doc: "The button that goes one period on."
      message :today, "Today", doc: "The button that goes to today."
      message :period, "Period", doc: "The accessible name of the choice of the period."
      message :day, "Day", doc: "The day period."
      message :week, "Week", doc: "The week period."
      message :month, "Month", doc: "The month period."
      message :no_events, "No events", doc: "The popover of a day without events."

      message :day_events,
              ".match {$n :integer}\n0 {{{$day}, no events}}\none {{{$day}, {$n} event}}\n* {{{$day}, {$n} events}}",
              doc: "The accessible name of a day of the month."

      message :more, "+{$n :integer} more", doc: "The button of a day with more events than show."
      message :events_of, "Events of {$day}", doc: "The accessible name of the popover of a day."

      message :moved, "{$title}, {$when}. Moved.",
        doc: "The status after an event moves: its title, and its new start and end."
    end

    stories do
      story :month do
        props label: "Brews",
              date: "2026-11-12",
              today: "2026-11-12",
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12T08:00:00Z",
                  end: "2026-11-12T10:00:00Z"
                },
                %{
                  id: "e2",
                  title: "Fermentation",
                  start: "2026-11-10",
                  end: "2026-11-17",
                  all_day: true,
                  decoration: :info
                }
              ]

        handles [:period_change, :date_change, :activate, :range, :move]
        text :heading, "November 2026"
        part :bar
        root attrs: [data_start: "2026-10-26", data_end: "2026-12-06"]
      end

      story :range do
        description "The caller loaded the shown days: the calendar asks for none."

        props label: "Brews",
              period: :week,
              date: "2026-11-12",
              week_starts_on: 7,
              time_zone: "Europe/Berlin",
              range: %{start: "2026-11-01", end: "2026-11-30"}

        handles [:date_change, :period_change, :range]

        root attrs: [
               data_start: "2026-11-08",
               data_end: "2026-11-14",
               data_range_start: "2026-11-01",
               data_range_end: "2026-11-30"
             ]
      end

      story :week do
        props label: "Brews",
              period: :week,
              date: "2026-11-12",
              today: "2026-11-12",
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12T08:00:00Z",
                  end: "2026-11-12T10:00:00Z"
                },
                %{
                  id: "e3",
                  title: "Boil",
                  start: "2026-11-12T09:00:00Z",
                  end: "2026-11-12T11:00:00Z"
                }
              ]

        handles [:period_change, :date_change, :activate, :move]
        part :timed
        part :column
      end

      # The slot renders each event with the caller's own fields.
      story :slotted do
        props label: "Brews",
              period: :week,
              date: "2026-11-12",
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12",
                  all_day: true,
                  batch: "B-041"
                }
              ]

        slots content: [{:arg, :batch}]
        handles [:move]
        text :event, "B-041"
      end

      # An event of the slot moves as a plain one: by a drag, or by Shift
      # and an arrow from its content.
      story :slotted_move do
        props label: "Brews",
              period: :week,
              date: "2026-11-12",
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12T08:00:00Z",
                  end: "2026-11-12T10:00:00Z",
                  batch: "B-041"
                }
              ]

        handles [:move]
        slots content: [{Pyro.Components.Button, label: {:arg, :batch}, variant: :ghost}]
        part :event
      end

      # A timed event moves within the day by an hour.
      story :hourly do
        props label: "Brews",
              period: :day,
              date: "2026-11-12",
              step: 60,
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12T08:00:00Z",
                  end: "2026-11-12T10:00:00Z"
                }
              ]

        handles [:move, :date_change, :period_change, :activate]
        part :event
        root attrs: [data_step: "60"]
      end

      # An event at 9:07 (in the calendar's zone) moves to a quarter hour.
      story :unaligned do
        props label: "Brews",
              period: :day,
              date: "2026-11-12",
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12T08:07:00Z",
                  end: "2026-11-12T10:07:00Z"
                }
              ]

        handles [:move, :date_change, :period_change, :activate]
        part :event
      end

      # The tip of a move is in the page's locale.
      story :german_move do
        locale "de"

        props label: "Sude",
              period: :day,
              date: "2026-11-12",
              time_zone: "Europe/Berlin",
              events: [
                %{
                  id: "e1",
                  title: "Einmaischen",
                  start: "2026-11-12T08:00:00Z",
                  end: "2026-11-12T10:00:00Z"
                }
              ]

        handles [:move]
        part :event
      end

      # Other users drag: Ada drags Mash in, which would go to 2 PM.
      story :presence do
        props label: "Brews",
              period: :day,
              date: "2026-11-12",
              step: 60,
              time_zone: "Europe/Berlin",
              presence: true,
              moving_label: "Moving",
              moving: [%{id: "e1", user: %{id: "u1", name: "Ada", initials: "A"}}],
              remote_drops: [
                %{
                  id: "e1",
                  start: "2026-11-12T13:00:00Z",
                  end: "2026-11-12T15:00:00Z",
                  user: %{id: "u1", name: "Ada", initials: "A"}
                }
              ],
              events: [
                %{
                  id: "e1",
                  title: "Mash in",
                  start: "2026-11-12T08:00:00Z",
                  end: "2026-11-12T10:00:00Z"
                },
                %{
                  id: "e3",
                  title: "Boil",
                  start: "2026-11-12T10:00:00Z",
                  end: "2026-11-12T11:00:00Z"
                }
              ]

        handles [:move, :pick_up, :put_down, :drop_target]
        part :remote_preview
        text :remote_initials, "A"
        text :mover_initials, "A"
        text :mover_label, "Moving"
      end

      # Other users' drags in the month: Ada drags Fermentation to the 19th.
      story :presence_month do
        props label: "Brews",
              date: "2026-11-12",
              time_zone: "Europe/Berlin",
              presence: true,
              moving: [%{id: "e2", user: %{id: "u1", name: "Ada", initials: "A"}}],
              remote_drops: [
                %{
                  id: "e2",
                  start: "2026-11-19",
                  end: "2026-11-20",
                  user: %{id: "u1", name: "Ada", initials: "A"}
                }
              ],
              events: [
                %{
                  id: "e2",
                  title: "Fermentation",
                  start: "2026-11-10",
                  end: "2026-11-17",
                  all_day: true,
                  decoration: :info
                }
              ]

        handles [:move, :pick_up, :put_down, :drop_target]
        part :remote_preview
        text :mover_initials, "A"
        no_part :mover_label
      end

      story :day do
        props label: "Brews", period: :day, date: "2026-11-12", time_zone: "America/New_York"
        handles [:date_change]
        text :heading, "Thu, Nov 12, 2026"
      end

      story :german do
        locale "de"
        props label: "Sude", date: "2026-11-12", time_zone: "Europe/Berlin"
        handles [:date_change]
        text :heading, "November 2026"
        text :day_button, "26"
      end
    end

    conformance do
      behavior "Previous and Next send the day one period away" do
        story :month
        click label: "Next"
        emitted :date_change, date: "2026-12-12"
        click label: "Previous"
        emitted :date_change, date: "2026-10-12"
      end

      behavior "the arrow keys move between the days; Page Down goes a month on" do
        story :month
        focus part: :day_button
        press "ArrowRight"
        focused label: "October 27, 2026, no events"
        press "PageDown"
        emitted :date_change, date: "2026-11-27"
      end

      behavior "the shown days outside the loaded range send range" do
        story :month
        emitted :range, start: "2026-10-26", end: "2026-12-06"
      end

      behavior "a press on an event sends activate" do
        story :week
        click part: :event
        emitted :activate, id: "e1"
      end

      behavior "Shift and an arrow move an event by a day" do
        story :week
        focus part: :event
        press "Shift+ArrowRight"
        emitted :move, id: "e1", start: "2026-11-13T08:00:00Z", end: "2026-11-13T10:00:00Z"
        visible text: "Fri, Nov 13, 9:00 – 11:00 AM"

        attrs part: :preview,
              where: [data_place: "timed", data_day: "2026-11-13"],
              data_on: true,
              style: "--_top: 540; --_len: 120;"

        press "Shift+ArrowLeft"
        emitted :move, id: "e1", start: "2026-11-11T08:00:00Z", end: "2026-11-11T10:00:00Z"
        visible text: "Wed, Nov 11, 9:00 – 11:00 AM"
        attrs part: :preview, where: [data_place: "timed", data_day: "2026-11-11"], data_on: true
        attrs part: :preview, where: [data_place: "timed", data_day: "2026-11-13"], data_on: nil
      end

      behavior "Shift and an arrow show a ghost of an event on the days it would cover" do
        story :month
        focus text: "Fermentation"
        press "Shift+ArrowRight"
        emitted :move, id: "e2", start: "2026-11-11", end: "2026-11-18"

        attrs part: :preview,
              where: [data_place: "bar", data_day: "2026-11-09"],
              data_on: true,
              style: "--_col: 3; --_span: 5; --_lane: 2;"

        attrs part: :preview,
              where: [data_place: "bar", data_day: "2026-11-16"],
              data_on: true,
              style: "--_col: 1; --_span: 3; --_lane: 1;"

        attrs part: :preview, where: [data_place: "bar", data_day: "2026-11-23"], data_on: nil
        attrs part: :day, where: [data_day: "2026-11-11"], data_preview: nil
        focus label: "Next"
        attrs part: :preview, where: [data_place: "bar", data_day: "2026-11-09"], data_on: nil
      end

      behavior "a drag puts the event's start on the day under the pointer and shows its ghost there" do
        story :month
        drag text: "Fermentation", to: [label: "November 19, 2026, no events"]
        selection ""

        attrs part: :preview,
              where: [data_place: "bar", data_day: "2026-11-16"],
              data_on: true,
              style: "--_col: 4; --_span: 4; --_lane: 1;"

        attrs part: :preview,
              where: [data_place: "bar", data_day: "2026-11-23"],
              data_on: true,
              style: "--_col: 1; --_span: 4; --_lane: 1;"

        attrs part: :preview, where: [data_place: "bar", data_day: "2026-11-09"], data_on: nil
        visible text: "Thu, Nov 19 – Thu, Nov 26"
        drop label: "November 19, 2026, no events"
        emitted :move, id: "e2", start: "2026-11-19", end: "2026-11-26"
        attrs part: :preview, where: [data_place: "bar", data_day: "2026-11-16"], data_on: nil
        attrs part: :event, where: [data_id: "e2", data_place: "bar"], data_dragging: nil
        selection ""
      end

      behavior "a drag of an all-day event shows its ghost in the all-day row of each day" do
        story :slotted
        drag text: "B-041", to: [part: :column, where: [data_day: "2026-11-14"]]

        attrs part: :preview,
              where: [data_place: "all-day", data_day: "2026-11-14"],
              data_on: true

        attrs part: :preview, where: [data_place: "all-day", data_day: "2026-11-12"], data_on: nil
        drop part: :column, where: [data_day: "2026-11-14"]
        attrs part: :preview, where: [data_place: "all-day", data_day: "2026-11-14"], data_on: nil
      end

      behavior "a drag in the hours puts the event's start at the time under the pointer, to the step" do
        story :hourly
        viewport {1280, 1800}
        drag part: :event, to: [part: :hours], at: {0.5, 0.59}
        selection ""

        attrs part: :preview,
              where: [data_place: "timed"],
              data_on: true,
              style: "--_top: 840; --_len: 120;"

        visible text: "Thu, Nov 12, 2:00 – 4:00 PM"
        drop part: :hours, at: {0.5, 0.59}
        emitted :move, id: "e1", start: "2026-11-12T13:00:00Z", end: "2026-11-12T15:00:00Z"
        attrs part: :preview, where: [data_place: "timed"], data_on: nil
      end

      behavior "Shift and the up and down arrows move a timed event by the step, 15 minutes" do
        story :week
        focus part: :event
        press "Shift+ArrowDown"
        emitted :move, id: "e1", start: "2026-11-12T08:15:00Z", end: "2026-11-12T10:15:00Z"
        visible text: "Thu, Nov 12, 9:15 – 11:15 AM"
        press "Shift+ArrowUp"
        emitted :move, id: "e1", start: "2026-11-12T07:45:00Z", end: "2026-11-12T09:45:00Z"
        visible text: "Thu, Nov 12, 8:45 – 10:45 AM"
      end

      behavior "step sets the minutes of a move within the day" do
        story :hourly
        focus part: :event
        press "Shift+ArrowDown"
        emitted :move, id: "e1", start: "2026-11-12T09:00:00Z", end: "2026-11-12T11:00:00Z"
        visible text: "Thu, Nov 12, 10:00 AM – 12:00 PM"
      end

      behavior "a key move snaps the start to a multiple of the step in the calendar's zone and keeps the length" do
        story :unaligned
        focus part: :event
        press "Shift+ArrowDown"
        emitted :move, id: "e1", start: "2026-11-12T08:15:00Z", end: "2026-11-12T10:15:00Z"
        visible text: "Thu, Nov 12, 9:15 – 11:15 AM"
        press "Shift+ArrowUp"
        emitted :move, id: "e1", start: "2026-11-12T08:00:00Z", end: "2026-11-12T10:00:00Z"
        visible text: "Thu, Nov 12, 9:00 – 11:00 AM"
      end

      behavior "the tip of a move is in the page's locale" do
        story :german_move
        focus part: :event
        press "Shift+ArrowDown"
        emitted :move, id: "e1", start: "2026-11-12T08:15:00Z", end: "2026-11-12T10:15:00Z"
        visible text: "Do., 12. Nov., 09:15–11:15 Uhr"
      end

      behavior "the tip of a key move hides when the focus leaves the event" do
        story :hourly
        focus part: :event
        press "Shift+ArrowDown"
        visible part: :tip
        focus label: "Next"
        not_visible part: :tip
      end

      behavior "another user's drag shows the event dashed and where it would go" do
        story :presence

        attrs part: :event, where: [data_id: "e1"], data_moving: "A"
        attrs part: :mover, title: "Ada"
        attrs part: :event, where: [data_id: "e3"], data_moving: nil

        attrs part: :remote_preview,
              where: [data_id: "e1", data_place: "timed"],
              title: "Ada",
              style: "--_top: 840; --_len: 120;"
      end

      behavior "an event that another user drags does not move, by a key or a drag" do
        story :presence
        focus part: :event, where: [data_id: "e1"]
        press "Shift+ArrowDown"
        not_emitted :move
        press "Shift+ArrowRight"
        not_emitted :move
        drag part: :event, where: [data_id: "e1"], to: [part: :hours], at: {0.5, 0.8}
        not_emitted :pick_up
        not_visible part: :preview
        drop part: :hours, at: {0.5, 0.8}
        not_emitted :move
        not_emitted :put_down
      end

      behavior "a drag sends pick_up, the place it would go and put_down" do
        story :presence
        drag part: :event, where: [data_id: "e3"], to: [part: :hours], at: {0.5, 0.59}
        emitted :pick_up, id: "e3"

        emitted :drop_target,
          id: "e3",
          start: "2026-11-12T13:00:00Z",
          end: "2026-11-12T14:00:00Z"

        drop part: :hours, at: {0.5, 0.59}
        emitted :put_down, id: "e3"
        emitted :move, id: "e3", start: "2026-11-12T13:00:00Z", end: "2026-11-12T14:00:00Z"
      end

      behavior "another user's drag in the month shows their ghost on the days where it would go" do
        story :presence_month

        attrs part: :remote_preview,
              where: [data_id: "e2", data_place: "bar"],
              style: "--_col: 4; --_span: 2; --_lane: 1;"

        attrs part: :day, where: [data_day: "2026-11-19"], data_remote: nil
        attrs part: :event, where: [data_id: "e2", data_place: "bar"], data_moving: "A"
      end

      behavior "Shift and an arrow move an event of the content slot" do
        story :slotted_move
        focus text: "B-041"
        press "Shift+ArrowRight"
        emitted :move, id: "e1", start: "2026-11-13T08:00:00Z", end: "2026-11-13T10:00:00Z"
        press "Shift+ArrowDown"
        emitted :move, id: "e1", start: "2026-11-12T08:15:00Z", end: "2026-11-12T10:15:00Z"
      end
    end
  end
end
