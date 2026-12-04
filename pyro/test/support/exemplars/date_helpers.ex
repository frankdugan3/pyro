defmodule Pyro.Exemplars.DateHelpers do
  @moduledoc false
  # Dates through the built-in functions (`Pyro.Expr.Functions`): a day is
  # an ISO date string in both targets. The template calls `week_start/2`
  # itself; the helpers call `date_add/2`, `date_diff/2`, `month_start/1`
  # and `month_end/1`.
  use Pyro.Component, design: "../design.json"

  component :ex_date_helpers do
    description "Date helpers."
    guide "An exemplar of dates in helpers."

    prop :day, :string, required?: true, doc: "A day, an ISO date."
    prop :week_starts_on, :integer, default: 1, doc: "1 is Monday, 7 is Sunday."

    helper :next_month do
      arg :day, :string
      returns :string
      doc "The first day of the next month."
      examples [{["2026-11-12"], "2026-12-01"}, {["2026-12-31"], "2027-01-01"}]
      body do: date_add(month_end(day), 1)
    end

    helper :month_days do
      arg :day, :string
      returns :integer
      doc "The number of days of the month."
      examples [{["2026-02-10"], 28}, {["2028-02-10"], 29}, {["2026-11-30"], 30}]
      body do: date_diff(month_end(day), month_start(day)) + 1
    end

    helper :days_between do
      arg :from, :string
      arg :to, :string
      returns :integer
      doc "The days from `from` to `to`, negative when `to` is before."
      examples [{["2026-11-12", "2026-12-01"], 19}, {["2026-03-30", "2026-03-28"], -2}]
      body do: date_diff(to, from)
    end

    helper :before do
      arg :a, :string
      arg :b, :string
      returns :boolean
      doc "Whether `a` is before `b`."
      examples [{["2026-11-12", "2026-12-01"], true}, {["2026-12-01", "2026-12-01"], false}]
      body do: date_diff(b, a) > 0
    end

    template ~PYRO"""
    <p>
      <span :part="start">{week_start(day, week_starts_on)}</span>
      <span :part="next">{next_month(day)}</span>
      <span :part="count">{Integer.to_string(month_days(day))}</span>
    </p>
    """

    stories do
      story :default do
        props day: "2026-11-12"
        text :start, "2026-11-09"
        text :next, "2026-12-01"
        text :count, "30"
      end
    end
  end
end
