defmodule Pyro.Exemplars.Axis do
  @moduledoc false
  # `zoom_keys` and `scroll_range`: + and − on a day step `zoom` (finest
  # first), and a pause in the scroll near an end of the axis sends `range`.
  # The controller moves a day with Shift and an arrow, by `Pyro.Dates`,
  # which it imports.
  use Pyro.Component, design: "../design.json"

  component :ex_axis do
    composite? true
    description "A horizontal axis of days."
    guide "An exemplar of `zoom_keys`, `scroll_range` and `Pyro.Dates`."

    prop :zoom, {:enum, [:day, :week, :month]}, default: :week, doc: "The scale."
    prop :start, :string, required?: true, doc: "The first day."
    prop :days, {:list, :string}, default: [], doc: "The days."

    event :zoom, detail: [zoom: {:enum, [:day, :week, :month]}], doc: "The user zoomed."
    event :range, detail: [start: :string, end: :string], doc: "The days to load."
    event :move, detail: [day: :string], doc: "The user moved a day."

    controller "axis.ts", emits: [:move]

    zoom_keys :zoom do
      items :day
    end

    scroll_range :range do
      on :scroll
      margin 5
    end

    template ~PYRO"""
    <div>
      <div :part="scroll" data-start={start} data-px="16" :on-keydown={controller(:keydown)}>
        <button :for={d <- days} :key={d} :part="day" type="button" data-day={d}>{d}</button>
      </div>
    </div>
    """

    stories do
      story :default do
        props start: "2026-11-01", days: ["2026-11-01", "2026-11-02"]
        handles [:zoom, :range, :move]
        part :scroll
      end
    end
  end
end
