defmodule Pyro.Components.Time do
  @moduledoc "A moment in text: relative (\"3 hours ago\"), or as a date and time."
  use Pyro.Component, design: "design.json"

  component :time do
    propagate [:color, :font_size, :font_weight]
    description "A moment in text: relative (\"3 hours ago\"), or as a date and time."

    guide """
    Use a time for when something happened or will, such as when a batch was
    brewed or a comment was written. `value` is an ISO 8601 date-time. By
    default it reads relative to now ("3 hours ago", "in 2 days") and
    follows the clock, so the text stays right while the page is open; the
    full date and time show on hover. `display: :datetime` or `:date` shows
    the moment itself instead. Either way the text is a `<time>` element
    whose `datetime` is the value.
    """

    prop :value, :string,
      required?: true,
      doc: "The moment, an ISO 8601 date-time such as \"2026-11-12T08:15:00Z\"."

    prop :display, {:enum, [:relative, :datetime, :date]},
      default: :relative,
      doc: "How the moment reads: relative to now, or as a date and time, or a date."

    prop :live, :boolean,
      default: true,
      doc: "When true, a relative time follows the clock while the page is open."

    template ~PYRO"""
    <span title={format(value, :datetime, date: :long, time: :short)}>
      <span :if={display == :relative and live} :part="relative">
        {format(value, :relative, live: true)}
      </span>
      <span :if={display == :relative and not live} :part="fixed">
        {format(value, :relative)}
      </span>
      <span :if={display == :datetime} :part="datetime">
        {format(value, :datetime, date: :medium, time: :short)}
      </span>
      <span :if={display == :date} :part="date">{format(value, :date, style: :medium)}</span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline;
    }

    [part~="datetime"], [part~="date"] {
      font-variant-numeric: tabular-nums;
    }
    """

    stories do
      story :default do
        props value: "2020-01-01T00:00:00Z"
        part :relative
      end

      story :fixed do
        props value: "2020-01-01T00:00:00Z", live: false
        part :fixed
        no_part :relative
      end

      story :datetime do
        props value: "2026-11-12T08:15:00Z", display: :datetime
        part :datetime
      end

      story :date do
        props value: "2026-11-12T08:15:00Z", display: :date
        text :date, "Nov 12, 2026"
      end

      story :german do
        locale "de"
        props value: "2026-11-12T08:15:00Z", display: :date
        text :date, "12.11.2026"
      end
    end
  end
end
