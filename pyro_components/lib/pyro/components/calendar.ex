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
    """

    controller "calendar.ts", emits: [:range]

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

    slot :content,
      arg: @event,
      doc:
        "The content of each event, such as a link to its record. It gets the event, with the caller's own fields; the title without it. With it, an event is not a button and sends no `activate`: its content is what the user opens."

    event :period_change,
      detail: [period: {:enum, [:day, :week, :month]}],
      doc: "The user chose a period."

    event :date_change, detail: [date: :string], doc: "The user went to another day."
    event :activate, detail: [id: :string], doc: "The user opened an event."

    event :range,
      detail: [start: :string, end: :string],
      doc:
        "The shown days are not all in `range`: the first and the last shown day. Set `range` when their events load."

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

    range :range, event: :range, period: :period, date: :date

    template ~PYRO"""
    <section
      aria-label={label}
      aria-busy={busy}
      data-time-zone={time_zone || local_zone()}
      data-today={today}
      data-start={first_shown(date, period, week_starts_on)}
      data-end={last_shown(date, period, week_starts_on)}
      data-range-start={if range != nil, do: range.start, else: nil}
      data-range-end={if range != nil, do: range.end, else: nil}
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
                  decoration: e.decoration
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
                  <button
                    :if={not slotted?(:content)}
                    :part="event day_event_button"
                    type="button"
                    data-id={e.id}
                    data-decoration={e.decoration}
                    title={e.title}
                    :on-click={emit(:activate, id: e.id)}
                  >{if e.all_day == true,
                    do: e.title,
                    else: format(local_minutes(e.start, time_zone), :time) <> " " <> e.title}</button>
                  <span
                    :if={slotted?(:content)}
                    :part="event day_event_content"
                    data-id={e.id}
                    data-decoration={e.decoration}
                    title={e.title}
                  >{if e.all_day == true,
                    do: "",
                    else: format(local_minutes(e.start, time_zone), :time) <> " "}<:slot
                    name="content"
                    arg={e}
                  /></span>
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
              <button
                :if={not slotted?(:content)}
                :part="event bar_event"
                type="button"
                data-id={s.item.id}
                data-decoration={s.item.decoration}
                title={s.item.title}
                :on-click={emit(:activate, id: s.item.id)}
              >{if s.item.from == s.item.to and s.item.start >= 0,
                do: format(s.item.start, :time) <> " " <> s.item.title,
                else: s.item.title}</button>
              <span
                :for={e <- Enum.filter(events, fn x -> slotted?(:content) and x.id == s.item.id end)}
                :key={e.id}
                :part="event bar_event_content"
                data-id={e.id}
                data-decoration={e.decoration}
                title={e.title}
              >{if s.item.from == s.item.to and s.item.start >= 0,
                do: format(s.item.start, :time) <> " ",
                else: ""}<:slot name="content" arg={e} /></span>
            </div>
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
                    title: e.title,
                    from: local_day(e.start, time_zone),
                    to: local_day(e.end || e.start, time_zone),
                    start: if(e.all_day == true, do: -1, else: local_minutes(e.start, time_zone)),
                    stop:
                      if(e.all_day == true, do: -1, else: local_minutes(e.end || e.start, time_zone)),
                    decoration: e.decoration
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
                <button
                  :if={not slotted?(:content)}
                  :part="event all_day_event"
                  type="button"
                  data-id={e.id}
                  data-decoration={e.decoration}
                  title={e.title}
                  :on-click={emit(:activate, id: e.id)}
                >{e.title}</button>
                <span
                  :if={slotted?(:content)}
                  :part="event all_day_event_content"
                  data-id={e.id}
                  data-decoration={e.decoration}
                  title={e.title}
                ><:slot name="content" arg={e} /></span>
              </li>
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
                <button
                  :if={not slotted?(:content)}
                  :part="event timed_event"
                  type="button"
                  data-id={t.item.id}
                  data-decoration={t.item.decoration}
                  title={t.item.title}
                  :on-click={emit(:activate, id: t.item.id)}
                >{if t.top >= 0, do: format(t.top, :time) <> " " <> t.item.title, else: t.item.title}</button>
                <span
                  :for={e <- Enum.filter(events, fn x -> slotted?(:content) and x.id == t.item.id end)}
                  :key={e.id}
                  :part="event timed_event_content"
                  data-id={e.id}
                  data-decoration={e.decoration}
                  title={e.title}
                >{if t.top >= 0, do: format(t.top, :time) <> " ", else: ""}<:slot
                  name="content"
                  arg={e}
                /></span>
              </div>
              <span :if={c.day == today} :part="now" aria-hidden="true"></span>
            </div>
          </div>
        </div>
      </div>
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

        handles [:period_change, :date_change, :activate, :range]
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

        handles [:period_change, :date_change, :activate]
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
        text :all_day_event_content, "B-041"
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
        click part: :timed_event
        emitted :activate, id: "e1"
      end
    end
  end
end
