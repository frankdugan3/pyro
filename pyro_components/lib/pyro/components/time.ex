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
    full date and time show on hover. `display` picks a preset instead:
    `:datetime`, `:date` or `:time`. For other fields, `format` is a CLDR
    skeleton that names them ("yMMMd", "EEEEjm", "MMMd"), and wins over
    `display`; the locale orders the fields, as everywhere on the page.
    Either way the text is a `<time>` element whose `datetime` is the
    value.
    """

    prop :value, :string,
      required?: true,
      doc: "The moment, an ISO 8601 date-time such as \"2026-11-12T08:15:00Z\"."

    prop :display, {:enum, [:relative, :datetime, :date, :time]},
      default: :relative,
      doc: "How the moment reads: relative to now, a date and time, a date, or a time."

    prop :format, :string,
      doc:
        "The fields to show as a CLDR skeleton, such as \"yMMMd\" (a date with the month's short name) or \"EEEEjm\" (the weekday and the time). Wins over `display`."

    prop :live, :boolean,
      default: true,
      doc: "When true, a relative time follows the clock while the page is open."

    template ~PYRO"""
    <span title={format(value, :datetime, date: :long, time: :short)}>
      <span :if={format != nil} :part="custom">{format(value, :datetime, skeleton: format)}</span>
      <span :if={format == nil and display == :relative and live} :part="relative">
        {format(value, :relative, live: true)}
      </span>
      <span :if={format == nil and display == :relative and not live} :part="fixed">
        {format(value, :relative)}
      </span>
      <span :if={format == nil and display == :datetime} :part="datetime">
        {format(value, :datetime, date: :medium, time: :short)}
      </span>
      <span :if={format == nil and display == :date} :part="date">
        {format(value, :date, style: :medium)}
      </span>
      <span :if={format == nil and display == :time} :part="time">
        {format(value, :time, style: :short)}
      </span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline;
    }

    [part~="datetime"], [part~="date"], [part~="time"], [part~="custom"] {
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

      story :time do
        props value: "2026-11-12T08:15:00Z", display: :time
        part :time
      end

      story :format do
        props value: "2026-11-12T08:15:00Z", format: "EEEEMMMMd"
        text :custom, "Thursday, November 12"
        no_part :relative
      end

      story :german do
        locale "de"
        props value: "2026-11-12T08:15:00Z", display: :date
        text :date, "12.11.2026"
      end

      story :german_format do
        locale "de"
        props value: "2026-11-12T08:15:00Z", format: "EEEEMMMMd"
        text :custom, "Donnerstag, 12. November"
      end
    end
  end
end
