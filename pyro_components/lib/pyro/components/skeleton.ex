defmodule Pyro.Components.Skeleton do
  @moduledoc "A shimmering placeholder in the layout of a view while the view loads."
  use Pyro.Component, design: "design.json"

  component :skeleton do
    propagate [:color]
    description "A shimmering placeholder in the layout of a view while the view loads."

    guide """
    Show a skeleton while a view loads for the first time, in the shape of
    `shape`: table, cards, list, calendar, board, form or text. Set `rows`
    to the number of rows, cards, fields, lines or weeks that you expect;
    each shape has its own default. The skeleton is one status ("Loading")
    for assistive technology, and its shapes are hidden. The shimmer stops
    with prefers-reduced-motion. Use a spinner for a short wait inside a
    view that already shows.
    """

    prop :shape, {:enum, [:table, :cards, :list, :calendar, :board, :form, :text]},
      default: :text,
      reflect?: true,
      doc: "The layout of the view that loads."

    prop :rows, :integer,
      doc:
        "The number of rows, cards, fields, lines or weeks. Without it, the shape's own number."

    messages do
      message :loading, "Loading", doc: "The status text for assistive technology."
    end

    helper :count do
      arg :shape, {:enum, [:table, :cards, :list, :calendar, :board, :form, :text]}
      arg :rows, {:optional, :integer}
      returns :integer
      doc "The number of rows of a shape: `rows` when it is set, else the shape's own."

      examples [
        {[:table, nil], 6},
        {[:calendar, nil], 5},
        {[:text, nil], 3},
        {[:list, 2], 2},
        {[:form, -1], 4}
      ]

      body do
        if rows != nil and rows > 0,
          do: rows,
          else:
            if(shape == :calendar,
              do: 5,
              else:
                if(shape == :board,
                  do: 3,
                  else: if(shape == :form, do: 4, else: if(shape == :text, do: 3, else: 6))
                )
            )
      end
    end

    template ~PYRO"""
    <div role="status" aria-busy="true">
      <span :sr-only :part="label">{msg(:loading)}</span>
      <div :part="shape" aria-hidden="true">
        <div :if={shape == :table} :part="table">
          <div :part="table_head">
            <span :for={col <- 0..4} :part="bone head_bone"></span>
          </div>
          <div :for={row <- 0..(count(shape, rows) - 1)} :part="table_row" data-row={row}>
            <span :for={col <- 0..4} :part="bone cell_bone" data-col={col}></span>
          </div>
        </div>
        <div :if={shape == :cards} :part="cards">
          <div :for={card <- 0..(count(shape, rows) - 1)} :part="card" data-card={card}>
            <span :part="bone card_title"></span>
            <span :part="bone card_line"></span>
            <span :part="bone card_short"></span>
            <div :part="card_foot">
              <span :part="bone card_pill"></span>
              <span :part="bone card_circle"></span>
            </div>
          </div>
        </div>
        <div :if={shape == :list} :part="list">
          <div :for={row <- 0..(count(shape, rows) - 1)} :part="list_row" data-row={row}>
            <span :part="bone list_circle"></span>
            <div :part="list_stack">
              <span :part="bone list_title"></span>
              <span :part="bone list_short"></span>
            </div>
            <span :part="bone list_pill"></span>
          </div>
        </div>
        <div :if={shape == :calendar} :part="month">
          <div :part="calendar_head">
            <span :part="bone calendar_title"></span>
            <span :part="bone calendar_pill"></span>
          </div>
          <div :part="calendar">
            <div :for={day <- 0..(7 * count(shape, rows) - 1)} :part="day" data-day={day}>
              <span :part="bone day_number"></span>
              <span :if={rem(day, 3) == 0} :part="bone day_event"></span>
            </div>
          </div>
        </div>
        <div :if={shape == :board} :part="board">
          <div :for={lane <- 0..3} :part="lane" data-lane={lane}>
            <span :part="bone lane_title"></span>
            <div
              :for={card <- 0..(max(1, count(shape, rows) - rem(lane, 2)) - 1)}
              :part="lane_card"
              data-card={card}
            >
              <span :part="bone lane_line"></span>
              <span :part="bone lane_short"></span>
            </div>
          </div>
        </div>
        <div :if={shape == :form} :part="form">
          <div :for={field <- 0..(count(shape, rows) - 1)} :part="field" data-field={field}>
            <span :part="bone field_label"></span>
            <span :part="bone field_input"></span>
          </div>
        </div>
        <div :if={shape == :text} :part="text">
          <span :for={line <- 0..(count(shape, rows) - 1)} :part="bone line" data-line={line}></span>
        </div>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      inline-size: 100%;
    }

    [part~="shape"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
    }

    /* Every bone shimmers. */
    [part~="bone"] {
      display: block;
      inline-size: 100%;
      block-size: 1rem;
      border-radius: --radius(small);
      background-image: linear-gradient(90deg, --color(neutral, muted) 0%, --color(neutral, hover) 40%, --color(neutral, muted) 80%);
      background-size: 300% 100%;
      animation: skeleton-shimmer calc(--duration(slow) * 5) ease-in-out infinite;
    }

    @keyframes skeleton-shimmer {
      from {
        background-position: 100% 0;
      }

      to {
        background-position: 0% 0;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="bone"] {
        animation: none;
      }
    }

    [part~="card-short"], [part~="list-short"], [part~="lane-short"] {
      inline-size: 55%;
    }

    [part~="card-title"], [part~="list-title"], [part~="calendar-title"], [part~="lane-title"] {
      inline-size: 40%;
      block-size: 1.25rem;
    }

    [part~="card-circle"], [part~="list-circle"] {
      flex: none;
      inline-size: --size(avatar);
      block-size: --size(avatar);
      border-radius: --radius(pill);
    }

    [part~="card-pill"], [part~="list-pill"], [part~="calendar-pill"] {
      flex: none;
      inline-size: --space(16);
      block-size: 1.25rem;
      border-radius: --radius(pill);
    }

    /* The table: a head and rows with column bones of varied widths. */
    [part~="table"] {
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, selected);
      border-radius: --radius(container);
    }

    [part~="table-head"], [part~="table-row"] {
      display: grid;
      grid-template-columns: --size(icon) 2fr 3fr 1.5fr 1fr;
      gap: --space(4);
      align-items: center;
      padding: --space(3) --space(4);
      border-block-end: solid --border-width(control) --color(neutral, selected);
    }

    [part~="table-head"] {
      grid-template-columns: 2fr 3fr 1.5fr 1fr 1fr;
      background-color: --color(neutral, zebra);
    }

    [part~="table-row"]:last-child {
      border-block-end: 0;
    }

    [part~="head-bone"] {
      inline-size: 60%;
      block-size: 0.75rem;
    }

    [part~="cell-bone"]:is([data-col="0"]) {
      inline-size: --size(icon);
      block-size: --size(icon);
    }

    [part~="cell-bone"]:is([data-col="2"]) {
      inline-size: 80%;
    }

    [part~="cell-bone"]:is([data-col="4"]) {
      justify-self: end;
      inline-size: 50%;
    }

    /* The cards */
    [part~="cards"] {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(16rem, 1fr));
      gap: --space(4);
    }

    [part~="card"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
      padding: --space(4);
      border: solid --border-width(control) --color(neutral, selected);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
    }

    [part~="card-foot"] {
      display: flex;
      align-items: center;
      justify-content: space-between;
      margin-block-start: --space(2);
    }

    /* The list */
    [part~="list-row"] {
      display: flex;
      gap: --space(3);
      align-items: center;
      padding-block: --space(3);
      border-block-end: solid --border-width(control) --color(neutral, selected);
    }

    [part~="list-stack"] {
      display: flex;
      flex: 1;
      flex-direction: column;
      gap: --space(2);
    }

    /* The calendar: a month of days */
    [part~="month"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
    }

    [part~="calendar-head"] {
      display: flex;
      align-items: center;
      justify-content: space-between;
    }

    [part~="calendar"] {
      display: grid;
      grid-template-columns: repeat(7, 1fr);
      border-block-start: solid --border-width(control) --color(neutral, selected);
      border-inline-start: solid --border-width(control) --color(neutral, selected);
    }

    [part~="day"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      min-block-size: 6rem;
      padding: --space(2);
      border-inline-end: solid --border-width(control) --color(neutral, selected);
      border-block-end: solid --border-width(control) --color(neutral, selected);
    }

    [part~="day-number"] {
      inline-size: 1.25rem;
      block-size: 0.875rem;
    }

    [part~="day-event"] {
      block-size: 1.25rem;
      border-radius: --radius(control);
    }

    /* The board: lanes of cards */
    [part~="board"] {
      display: flex;
      gap: --space(4);
      overflow: hidden;
    }

    [part~="lane"] {
      display: flex;
      flex: none;
      flex-direction: column;
      gap: --space(3);
      inline-size: 17rem;
      padding: --space(3);
      border-radius: --radius(container);
      background-color: --color(neutral, zebra);
    }

    [part~="lane-card"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      padding: --space(3);
      border: solid --border-width(control) --color(neutral, selected);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    /* The form: labels and inputs in tracks */
    [part~="form"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(6) --space(4);
    }

    [part~="field"] {
      display: flex;
      flex: 1 1 12rem;
      flex-direction: column;
      gap: --space(2);
    }

    [part~="field-label"] {
      inline-size: 30%;
      block-size: 0.75rem;
    }

    [part~="field-input"] {
      block-size: --size(control);
      border-radius: --radius(control);
    }

    /* The text: lines, the last one shorter */
    [part~="text"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
    }

    [part~="line"]:last-child {
      inline-size: 65%;
    }

    @media (max-width: 40rem) {
      [part~="table-head"] {
        grid-template-columns: 1fr 1fr;
      }

      [part~="table-row"] {
        grid-template-columns: --size(icon) 1fr 1fr;
      }

      [part~="head-bone"]:nth-child(n + 3), [part~="cell-bone"]:nth-child(n + 4) {
        display: none;
      }

      [part~="cards"] {
        grid-template-columns: 1fr;
      }

      [part~="day"] {
        min-block-size: --space(12);
      }
    }
    """

    stories do
      story :text do
        root tag: :div, attrs: [role: "status", aria_busy: "true", data_shape: "text"]
        part :text
        no_part :table
        text :label, "Loading"
      end

      story :table do
        props shape: :table, rows: 3
        part :table_row
        part :cell_bone
      end

      story :cards do
        props shape: :cards, rows: 3
        part :card
      end

      story :list do
        props shape: :list, rows: 3
        part :list_row
      end

      story :calendar do
        props shape: :calendar, rows: 2
        part :day_event
      end

      story :board do
        props shape: :board
        part :lane_card
      end

      story :form do
        props shape: :form
        part :field_input
      end

      story :text_german do
        locale "de"
        text :label, "Wird geladen"
      end
    end
  end
end
