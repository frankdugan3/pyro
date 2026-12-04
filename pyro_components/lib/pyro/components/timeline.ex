defmodule Pyro.Components.Timeline do
  @moduledoc "A timeline of events: a list in time order, or a horizontal axis."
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

  @event {:map,
          [
            id: :string,
            date: :string,
            end: {:optional, :string},
            label: :string,
            decoration: {:optional, {:enum, [:neutral, :info, :success, :warning, :danger]}},
            menu: {:optional, {:list, @entry}}
          ], open: true}

  # An event on the axis: its first day and its days from the start.
  @item {:map, [id: :string, label: :string, offset: :integer, span: :integer]}
  @bar {:map, [item: @item, lane: :integer]}
  @tick {:map, [day: :string, offset: :integer]}

  component :timeline do
    propagate [:color, :cursor, :font, :font_family, :font_size, :text_align, :white_space]
    description "A timeline of events: a list in time order, or a horizontal axis."

    guide """
    Each event has an id, a date (an ISO date or date-time, shown in
    `time_zone`), an optional end, a label, and may have a decoration and a
    menu. The `content` slot renders an event, in the list and on the axis,
    and gets it whole; without it, an event shows its label. Give the
    events in time order. The week zoom marks the first day of each week,
    `week_starts_on`.

    Vertical, the timeline is a list. Horizontal, the events lie on an axis
    over `range` (the loaded days; the events' days without it), in lanes
    so their labels do not cover each other; the caller owns `zoom` (+ and
    − send `zoom`) and `range` (the timeline sends `range` when the user
    scrolls near an end). The arrow keys move between the events; Enter or
    a click sends `activate`. When someone handles `load_more` and
    `has_more` is true, a Load more button ends the list.
    """

    zoom_keys :zoom do
      items [:open, :bar_open]
    end

    scroll_range :range do
      on :scroll
    end

    roving :events do
      on :list
      items :open
      tab_stop true
      orientation :both
      wrap false
    end

    roving :bars do
      on :scroll
      items :bar_open
      tab_stop true
      orientation :both
      wrap false
    end

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the timeline."

    prop :orientation, {:enum, [:vertical, :horizontal]},
      default: :vertical,
      reflect?: true,
      doc: "Vertical: a list. Horizontal: an axis."

    # Whole: the axis spans every event's dates, and the bars share lanes.
    collection :events do
      doc "The events, in time order."
      shape @event
      whole true
    end

    prop :today, :string, doc: "Today (ISO), marked on the axis."

    prop :time_zone, :string,
      doc: "The time zone of the dates, an IANA name; defaults to the page's (`Pyro.Locale`)."

    prop :zoom, {:enum, [:day, :week, :month]},
      default: :week,
      reflect?: true,
      doc: "The scale of the axis. The caller sets it on `zoom`."

    prop :range, {:map, [start: :string, end: :string]},
      doc: "The loaded days of the axis. Without it, the axis spans the events."

    prop :week_starts_on, :integer,
      default: 1,
      doc:
        "The first day of the week, as `Date.day_of_week/1` (1 for Monday, 7 for Sunday): the week zoom marks it."

    prop :has_more, :boolean, default: false, doc: "When true, there are older events to load."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the events load."

    slot :content, arg: @event, doc: "An event. It gets the event; its label without it."

    event :activate, detail: [id: :string], doc: "The user opened an event."
    event :load_more, doc: "The user asked for older events."
    event :zoom, detail: [zoom: {:enum, [:day, :week, :month]}], doc: "The user zoomed in or out."

    event :range,
      detail: [start: :string, end: :string],
      doc: "The user scrolled near an end: the days to load."

    event :event_menu,
      detail: [event: :string, item: :string],
      doc: "The user chose an item of the menu of an event."

    helper :day_px do
      arg :zoom, {:enum, [:day, :week, :month]}
      returns :integer
      doc "The width of a day at a zoom, in pixels."
      examples [{[:day], 48}, {[:month], 4}]
      body do: if(zoom == :day, do: 48, else: if(zoom == :week, do: 16, else: 4))
    end

    helper :days do
      arg :from, :string
      arg :to, :string
      returns :integer
      doc "The days from `from` to `to`."
      examples [{["2026-11-01", "2026-11-12"], 11}]
      body do: date_diff(to, from)
    end

    helper :hd_of do
      arg :list, {:list, :string}
      returns :string
      doc "The first of a list that is not empty (an empty string for an empty one)."
      examples [{[["a", "b"]], "a"}]
      body do: List.first(list) || ""
    end

    helper :last_of do
      arg :list, {:list, :string}
      returns :string
      doc "The last of a list that is not empty (an empty string for an empty one)."
      examples [{[["a", "b"]], "b"}]
      body do: list_last(list) || ""
    end

    helper :ticks do
      arg :start, :string
      arg :stop, :string
      arg :zoom, {:enum, [:day, :week, :month]}
      arg :starts_on, :integer
      returns {:list, @tick}

      doc "The marks of the axis: each day, the first day of each week (`starts_on`, as `Date.day_of_week/1`) or each first of a month."

      examples [
        {["2026-11-01", "2026-11-20", :week, 1],
         [
           %{day: "2026-11-02", offset: 1},
           %{day: "2026-11-09", offset: 8},
           %{day: "2026-11-16", offset: 15}
         ]},
        {["2026-11-01", "2026-11-14", :week, 7],
         [
           %{day: "2026-11-01", offset: 0},
           %{day: "2026-11-08", offset: 7}
         ]}
      ]

      body do
        Enum.map(
          Enum.filter(date_range(start, stop), fn d -> is_mark(d, zoom, starts_on) end),
          fn d -> %{day: d, offset: date_diff(d, start)} end
        )
      end
    end

    helper :is_mark do
      arg :day, :string
      arg :zoom, {:enum, [:day, :week, :month]}
      arg :starts_on, :integer
      returns :boolean
      private? true

      body do
        zoom == :day or (zoom == :week and weekday(day) == starts_on) or
          (zoom == :month and month_start(day) == day)
      end
    end

    helper :lanes do
      arg :items, {:list, @item}
      arg :px, :integer
      returns {:list, @bar}
      doc "The events in lanes, packed in days: a label takes 7 px a character and 28 more."

      examples [
        {[
           [
             %{id: "a", label: "Mash", offset: 0, span: 1},
             %{id: "b", label: "Boil", offset: 1, span: 1}
           ],
           16
         ],
         [
           %{item: %{id: "a", label: "Mash", offset: 0, span: 4}, lane: 0},
           %{item: %{id: "b", label: "Boil", offset: 1, span: 4}, lane: 1}
         ]}
      ]

      body do
        pack_lanes(
          Enum.map(items, fn it ->
            %{
              id: it.id,
              label: it.label,
              offset: it.offset,
              span: max(it.span, div(grapheme_count(it.label) * 7 + 28 + px - 1, px))
            }
          end)
        )
      end
    end

    range :range, event: :range, period: :zoom

    template ~PYRO"""
    <section aria-label={label} aria-busy={busy} data-time-zone={time_zone}>
      <div :if={orientation == :horizontal} :part="toolbar">
        <div :part="zooms" role="group" aria-label={msg(:zoom)}>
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
      </div>
      <div :if={busy} :part="busy" aria-hidden="true"><span :part="busy_bar"></span></div>
      <p :if={Enum.empty?(events)} :part="empty">{msg(:no_events)}</p>
      <ol :if={orientation == :vertical} :part="list">
        <li
          :for={e <- events}
          :key={e.id}
          :part="item"
          data-id={e.id}
          data-decoration={e.decoration}
        >
          <span :part="marker" aria-hidden="true"></span>
          <p :part="when">
            {if e.end != nil,
              do:
                msg(:span,
                  from:
                    format(local_day(e.date, time_zone), :date,
                      year: :numeric,
                      month: :short,
                      day: :numeric
                    ),
                  to:
                    format(local_day(e.end, time_zone), :date,
                      year: :numeric,
                      month: :short,
                      day: :numeric
                    )
                ),
              else:
                format(local_day(e.date, time_zone), :date,
                  year: :numeric,
                  month: :short,
                  day: :numeric
                )}
          </p>
          <button
            :part="open"
            type="button"
            :on-click={emit(:activate, id: e.id)}
          >
            <:slot name="content" arg={e}>{e.label}</:slot>
          </button>
          <div :if={not Enum.empty?(e.menu || [])} :part="menu">
            <Pyro.Components.Menu
              id={id_of(:menu) <> "-" <> e.id}
              icon_only
              size={:sm}
              label={msg(:actions, name: e.label)}
              :on-select={emit(:event_menu, event: e.id, item: detail(:id))}
            >
              <Pyro.Components.MenuItem
                :for={entry <- e.menu || []}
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
          </div>
        </li>
      </ol>
      <div
        :if={orientation == :horizontal and not Enum.empty?(events)}
        :part="scroll"
        data-start={if range != nil,
          do: range.start,
          else: local_day(hd_of(Enum.map(events, fn e -> e.date end)), time_zone)}
        data-px={Integer.to_string(day_px(zoom))}
        style={"--_px: " <> Integer.to_string(day_px(zoom))}
      >
        <div
          :part="canvas"
          role="list"
          aria-label={msg(:axis, label: label)}
          style={"--_days: " <>
            Integer.to_string(
              days(
                if(range != nil,
                  do: range.start,
                  else: local_day(hd_of(Enum.map(events, fn e -> e.date end)), time_zone)
                ),
                if(range != nil,
                  do: range.end,
                  else: local_day(last_of(Enum.map(events, fn e -> e.date end)), time_zone)
                )
              ) + 1
            )}
        >
          <span
            :for={t <-
              ticks(
                if(range != nil,
                  do: range.start,
                  else: local_day(hd_of(Enum.map(events, fn e -> e.date end)), time_zone)
                ),
                if(range != nil,
                  do: range.end,
                  else: local_day(last_of(Enum.map(events, fn e -> e.date end)), time_zone)
                ),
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
          <div
            :for={bar <-
              lanes(
                Enum.map(events, fn e ->
                  %{
                    id: e.id,
                    label: e.label,
                    offset:
                      days(
                        if(range != nil,
                          do: range.start,
                          else: local_day(hd_of(Enum.map(events, fn e -> e.date end)), time_zone)
                        ),
                        local_day(e.date, time_zone)
                      ),
                    span:
                      days(local_day(e.date, time_zone), local_day(e.end || e.date, time_zone)) + 1
                  }
                end),
                day_px(zoom)
              )}
            :key={bar.item.id}
            :part="bar"
            role="listitem"
            data-id={bar.item.id}
            style={"--_offset: " <>
              Integer.to_string(bar.item.offset) <>
              "; --_span: " <>
              Integer.to_string(bar.item.span) <> "; --_row: " <> Integer.to_string(bar.lane + 2)}
          >
            <button
              :part="bar_open"
              type="button"
              :on-click={emit(:activate, id: bar.item.id)}
            >
              <span :for={e <- Enum.filter(events, fn e -> e.id == bar.item.id end)} :key={e.id}>
                <:slot name="content" arg={e}>{e.label}</:slot>
              </span>
            </button>
          </div>
        </div>
      </div>
      <Pyro.Components.Button
        :if={has_more and handled?(:load_more)}
        :part="more"
        label={msg(:load_more)}
        variant={:ghost}
        size={:sm}
        icon="chevron-down"
        :on-click={emit(:load_more)}
      />
    </section>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: grid;
      gap: --space(3);
    }

    [part~="toolbar"], [part~="zooms"] {
      display: flex;
      gap: --space(1);
      align-items: center;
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
      animation: timeline-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes timeline-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
    }

    [part~="list"] {
      display: grid;
      gap: --space(3);
      margin: 0;
      padding: 0;
      padding-inline-start: --space(4);
      border-inline-start: solid --border-width(strong) --color(neutral, muted);
    }

    [part~="item"] {
      position: relative;
      display: grid;
      grid-template-columns: 1fr auto;
      gap: --space(1) --space(2);
    }

    [part~="marker"] {
      position: absolute;
      inset-block-start: --space(1);
      inset-inline-start: calc(-1 * --space(4) - --space(1));
      inline-size: --space(2);
      block-size: --space(2);
      border-radius: --radius(pill);
      background-color: --color(neutral, accent);
    }

    [part~="item"]:is([data-decoration="info"]) [part~="marker"] {
      background-color: --color(info, accent);
    }

    [part~="item"]:is([data-decoration="success"]) [part~="marker"] {
      background-color: --color(success, accent);
    }

    [part~="item"]:is([data-decoration="warning"]) [part~="marker"] {
      background-color: --color(warning, accent);
    }

    [part~="item"]:is([data-decoration="danger"]) [part~="marker"] {
      background-color: --color(danger, accent);
    }

    [part~="when"] {
      grid-column: 1 / -1;
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }

    [part~="open"], [part~="bar-open"] {
      min-inline-size: 0;
      padding: 0;
      border: 0;
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      text-align: start;
      cursor: pointer;

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    /* The template places the ticks and the bars by their days (`--_px` a
       day, `--_offset` and `--_span` in days); the bars' lanes are the rows
       of the canvas below the ticks' (`--_row`), so it is as tall as they. */
    [part~="scroll"] {
      --_px: 16;
      overflow-x: auto;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
    }

    [part~="canvas"] {
      --_days: 1;
      position: relative;
      display: grid;
      grid-template-rows: 28px;
      grid-template-columns: minmax(0, 1fr);
      grid-auto-rows: 32px;
      align-content: start;
      inline-size: calc(var(--_days) * var(--_px) * 1px);
      min-block-size: calc(--size(control) * 4);
      margin: 0;
      padding: 0;
    }

    [part~="tick"] {
      --_offset: 0;
      position: absolute;
      inset-block-start: 0;
      inset-inline-start: calc(var(--_offset) * var(--_px) * 1px);
      padding-inline-start: --space(1);
      border-inline-start: solid --border-width(control) --color(neutral, muted);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      white-space: nowrap;
    }

    [part~="bar"] {
      --_offset: 0;
      --_span: 1;
      --_row: 2;
      grid-row: var(--_row);
      grid-column: 1;
      align-self: start;
      justify-self: start;
      inline-size: calc(var(--_span) * var(--_px) * 1px);
      margin-inline-start: calc(var(--_offset) * var(--_px) * 1px);
      padding: 0 --space(1);
      overflow: hidden;
      border-radius: --radius(small);
      background-color: --color(primary, subtle);
      color: --color(primary, contrast);
      font-size: --font-size(small);
      white-space: nowrap;
    }
    """

    messages do
      message :zoom, "Zoom", doc: "The accessible name of the zoom choice."
      message :days, "Days", doc: "The day zoom."
      message :weeks, "Weeks", doc: "The week zoom."
      message :months, "Months", doc: "The month zoom."
      message :no_events, "No events.", doc: "The timeline without events."
      message :load_more, "Load more", doc: "The button that loads older events."
      message :axis, "{$label}, time axis", doc: "The accessible name of the horizontal axis."
      message :actions, "Actions for {$name}", doc: "The accessible name of the menu of an event."
      message :span, "{$from} → {$to}", doc: "The dates of an event that spans days."
    end

    stories do
      story :vertical do
        props label: "History",
              time_zone: "Europe/Berlin",
              events: [
                %{id: "e1", date: "2026-11-02", label: "Brewed", decoration: :info},
                %{id: "e2", date: "2026-11-04", end: "2026-11-18", label: "Fermented"},
                %{
                  id: "e3",
                  date: "2026-11-20T09:00:00Z",
                  label: "Bottled",
                  menu: [%{id: "undo", label: "Undo"}]
                }
              ]

        handles [:activate, :event_menu]
        text :open, "Brewed"
        text :when, "Nov 2, 2026"
      end

      story :horizontal do
        props label: "History",
              orientation: :horizontal,
              time_zone: "Europe/Berlin",
              range: %{start: "2026-11-01", end: "2026-11-30"},
              events: [
                %{id: "e1", date: "2026-11-02", label: "Brewed"},
                %{id: "e2", date: "2026-11-04", end: "2026-11-18", label: "Fermented"},
                %{id: "e3", date: "2026-11-20", label: "Bottled"}
              ]

        handles [:activate, :zoom, :range]
        part :tick
        part :bar
      end

      # The `content` slot renders the bars too, with the caller's fields;
      # the weeks start on Sunday.
      story :horizontal_content do
        props label: "History",
              orientation: :horizontal,
              week_starts_on: 7,
              range: %{start: "2026-11-01", end: "2026-11-21"},
              events: [
                %{id: "e1", date: "2026-11-02", label: "Brewed", tank: "Tank 1"},
                %{id: "e2", date: "2026-11-09", label: "Bottled", tank: "Tank 2"}
              ]

        slots content: [{:arg, :label}, " · ", {:arg, :tank}]
        handles [:activate]
        text :bar_open, "Brewed · Tank 1"
        text :tick, "Nov 1"
      end

      story :german do
        locale "de"

        props label: "Verlauf",
              time_zone: "Europe/Berlin",
              has_more: true,
              events: [%{id: "e1", date: "2026-11-02", label: "Gebraut"}]

        handles [:load_more]
        text :when, "2. Nov. 2026"
        text :more, "Mehr laden"
      end
    end

    conformance do
      behavior "the arrows move between the events; Enter opens one" do
        story :vertical
        focus part: :open
        press "ArrowDown"
        press "Enter"
        emitted :activate, id: "e2"
      end

      behavior "+ and - zoom the axis" do
        story :horizontal
        focus part: :bar_open
        press "+"
        emitted :zoom, zoom: "day"
        press "-"
        emitted :zoom, zoom: "month"
      end
    end
  end
end
