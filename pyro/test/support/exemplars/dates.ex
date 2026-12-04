defmodule Pyro.Exemplars.Dates do
  @moduledoc false
  # `format(value, :date | :date_range | :time | :datetime, options)`: CLDR
  # at run time, `localize` in LiveView (`<Lib>.Live.Format`) and `Intl` in
  # Solid (`format.ts`), in the page's locale and zone. A date in text is a
  # `<time datetime>`. The stories hold a range in one month, across months
  # and across years, a 12- and 24-hour time, an instant in the page's zone
  # (the story's `time_zone`), in a prop's zone and in its own
  # (`zone: :keep`).
  use Pyro.Component, design: "../design.json"

  component :ex_dates do
    description "Dates in the locale."
    guide "An exemplar of `format/3` for dates and times."

    prop :day, :string, required?: true, doc: "A day, an ISO date."
    prop :from, :string, required?: true, doc: "The first day of a range."
    prop :to, :string, required?: true, doc: "The last day of a range."
    prop :minutes, :integer, default: 0, doc: "A time, in minutes since midnight."
    prop :at, :string, default: "2026-11-12T23:30:00Z", doc: "A date-time."
    prop :time_zone, :string, doc: "The time zone, an IANA name; the page's when nil."

    template ~PYRO"""
    <p>
      <span :part="month">{format(day, :date, month: :long, year: :numeric)}</span>
      <span :part="weekday">{format(day, :date, weekday: :short, month: :short, day: :numeric)}</span>
      <span :part="range">{format({from, to}, :date_range)}</span>
      <span :part="time">{format(minutes, :time)}</span>
      <span :part="local">{local_day(at, time_zone) <>
        " " <> format(local_minutes(at, time_zone), :time)}</span>
      <span :part="stamp">{format(at, :datetime, date: :medium, time: :short)}</span>
      <span :part="kept">{format("2026-11-12T08:15:00-05:00", :time, zone: :keep)}</span>
    </p>
    """

    stories do
      story :default do
        props day: "2026-11-12", from: "2026-11-16", to: "2026-11-22", minutes: 905
        text :month, "November 2026"
        text :weekday, "Thu, Nov 12"
        text :range, "Nov 16 – 22, 2026"
        text :time, "3:05 PM"
        text :local, "2026-11-12 11:30 PM"
        text :stamp, "Nov 12, 2026, 11:30 PM"
        text :kept, "8:15 AM"
      end

      story :across_years do
        props day: "2027-01-01", from: "2026-12-28", to: "2027-01-03"
        text :weekday, "Fri, Jan 1"
        text :range, "Dec 28, 2026 – Jan 3, 2027"
        text :time, "12:00 AM"
      end

      story :page_zone do
        time_zone "Europe/Berlin"
        props day: "2026-11-12", from: "2026-11-12", to: "2026-11-12"
        text :local, "2026-11-13 12:30 AM"
        text :stamp, "Nov 13, 2026, 12:30 AM"
        text :kept, "8:15 AM"
      end

      story :new_york do
        time_zone "Europe/Berlin"

        props day: "2026-11-12",
              from: "2026-11-12",
              to: "2026-11-12",
              time_zone: "America/New_York"

        text :local, "2026-11-12 6:30 PM"
      end

      story :invalid do
        props day: "soon", from: "2026-11-16", to: "2026-11-16"
        text :month, ""
        text :range, "Nov 16, 2026"
      end

      story :german do
        locale "de"
        props day: "2026-11-12", from: "2026-11-30", to: "2026-12-06", minutes: 905
        text :month, "November 2026"
        text :weekday, "Do., 12. Nov."
        text :range, "30.11. – 06.12.2026"
        text :time, "15:05"
        text :stamp, "12.11.2026, 23:30"
      end
    end
  end
end
