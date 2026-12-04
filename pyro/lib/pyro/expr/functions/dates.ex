# The date functions of Expr. A day is an ISO date string (`"2026-11-12"`)
# in both targets, so the functions take and give strings.

defmodule Pyro.Expr.Functions.DateAdd do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :date_add,
    args: [day: :string, days: :integer],
    returns: :string,
    doc: "The day `days` days after `day` (before it when negative)."

  examples [
    {["2026-11-12", 1], "2026-11-13"},
    {["2026-11-30", 1], "2026-12-01"},
    {["2026-01-01", -1], "2025-12-31"},
    {["2024-02-28", 1], "2024-02-29"},
    {["2026-11-12", 0], "2026-11-12"}
  ]

  def elixir(day, days), do: day |> Date.from_iso8601!() |> Date.add(days) |> Date.to_iso8601()

  def typescript,
    do: ~S"""
    (day: string, days: number): string =>
      new Date(Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)) - 1, Number(day.slice(8, 10)) + days))
        .toISOString()
        .slice(0, 10)
    """
end

defmodule Pyro.Expr.Functions.DateAddMonths do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :date_add_months,
    args: [day: :string, months: :integer],
    returns: :string,
    doc:
      "The day `months` months after `day` (before it when negative), on the same day of the month, or the last day of a shorter month."

  examples [
    {["2026-01-31", 1], "2026-02-28"},
    {["2024-01-31", 1], "2024-02-29"},
    {["2026-03-15", -1], "2026-02-15"},
    {["2026-11-12", 2], "2027-01-12"},
    {["2026-01-12", -13], "2024-12-12"}
  ]

  def elixir(day, months) do
    d = Date.from_iso8601!(day)
    total = d.year * 12 + d.month - 1 + months
    year = Integer.floor_div(total, 12)
    month = Integer.mod(total, 12) + 1

    year
    |> Date.new!(month, min(d.day, Calendar.ISO.days_in_month(year, month)))
    |> Date.to_iso8601()
  end

  def typescript,
    do: ~S"""
    (day: string, months: number): string => {
      const total = Number(day.slice(0, 4)) * 12 + Number(day.slice(5, 7)) - 1 + months;
      const year = Math.floor(total / 12);
      const month = total - year * 12;
      const last = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
      return new Date(Date.UTC(year, month, Math.min(Number(day.slice(8, 10)), last))).toISOString().slice(0, 10);
    }
    """
end

defmodule Pyro.Expr.Functions.DateDiff do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :date_diff,
    args: [to: :string, from: :string],
    returns: :integer,
    doc: "The days from `from` to `to`: negative when `to` is before `from` (`Date.diff/2`)."

  examples [
    {["2026-11-12", "2026-11-01"], 11},
    {["2026-11-01", "2026-11-12"], -11},
    {["2027-01-01", "2026-12-31"], 1},
    {["2026-11-12", "2026-11-12"], 0}
  ]

  def elixir(to, from), do: Date.diff(Date.from_iso8601!(to), Date.from_iso8601!(from))

  def typescript,
    do: ~S"""
    (to: string, from: string): number => {
      const utc = (d: string): number => Date.UTC(Number(d.slice(0, 4)), Number(d.slice(5, 7)) - 1, Number(d.slice(8, 10)));
      return Math.round((utc(to) - utc(from)) / 86400000);
    }
    """
end

defmodule Pyro.Expr.Functions.Weekday do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :weekday,
    args: [day: :string],
    returns: :integer,
    doc: "The day of the week of `day`, 1 for Monday to 7 for Sunday (`Date.day_of_week/1`)."

  examples [{["2026-11-12"], 4}, {["2026-11-15"], 7}, {["2026-11-09"], 1}]

  def elixir(day), do: day |> Date.from_iso8601!() |> Date.day_of_week()

  def typescript,
    do: ~S"""
    (day: string): number =>
      ((new Date(Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)) - 1, Number(day.slice(8, 10)))).getUTCDay() + 6) % 7) + 1
    """
end

defmodule Pyro.Expr.Functions.WeekStart do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :week_start,
    args: [day: :string, starts_on: :integer],
    returns: :string,
    doc:
      "The first day of the week of `day`, when weeks start on `starts_on` (1 for Monday to 7 for Sunday)."

  examples [
    {["2026-11-12", 1], "2026-11-09"},
    {["2026-11-12", 7], "2026-11-08"},
    {["2026-11-09", 1], "2026-11-09"},
    {["2026-11-08", 1], "2026-11-02"}
  ]

  def elixir(day, starts_on) do
    d = Date.from_iso8601!(day)
    d |> Date.add(-rem(Date.day_of_week(d) - starts_on + 7, 7)) |> Date.to_iso8601()
  end

  def typescript,
    do: ~S"""
    (day: string, startsOn: number): string => {
      const utc = Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)) - 1, Number(day.slice(8, 10)));
      const weekday = ((new Date(utc).getUTCDay() + 6) % 7) + 1;
      return new Date(utc - ((weekday - startsOn + 7) % 7) * 86400000).toISOString().slice(0, 10);
    }
    """
end

defmodule Pyro.Expr.Functions.MonthStart do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :month_start,
    args: [day: :string],
    returns: :string,
    doc: "The first day of the month of `day`."

  examples [{["2026-11-12"], "2026-11-01"}, {["2026-11-01"], "2026-11-01"}]

  def elixir(day),
    do: day |> Date.from_iso8601!() |> Date.beginning_of_month() |> Date.to_iso8601()

  def typescript, do: ~S|(day: string): string => day.slice(0, 8) + "01"|
end

defmodule Pyro.Expr.Functions.MonthEnd do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :month_end,
    args: [day: :string],
    returns: :string,
    doc: "The last day of the month of `day`."

  examples [
    {["2026-11-12"], "2026-11-30"},
    {["2024-02-03"], "2024-02-29"},
    {["2026-12-31"], "2026-12-31"}
  ]

  def elixir(day), do: day |> Date.from_iso8601!() |> Date.end_of_month() |> Date.to_iso8601()

  def typescript,
    do: ~S"""
    (day: string): string =>
      day.slice(0, 8) + String(new Date(Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)), 0)).getUTCDate()).padStart(2, "0")
    """
end

defmodule Pyro.Expr.Functions.DateRange do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :date_range,
    args: [first: :string, last: :string],
    returns: {:list, :string},
    doc: "The days from `first` to `last`, both included; none when `last` is before `first`."

  examples [
    {["2026-11-29", "2026-12-02"], ["2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02"]},
    {["2026-11-12", "2026-11-12"], ["2026-11-12"]},
    {["2026-11-12", "2026-11-11"], []}
  ]

  def elixir(first, last) do
    a = Date.from_iso8601!(first)
    b = Date.from_iso8601!(last)
    if Date.before?(b, a), do: [], else: Enum.map(Date.range(a, b), &Date.to_iso8601/1)
  end

  def typescript,
    do: ~S"""
    (first: string, last: string): string[] => {
      const utc = (d: string): number => Date.UTC(Number(d.slice(0, 4)), Number(d.slice(5, 7)) - 1, Number(d.slice(8, 10)));
      const start = utc(first);
      const count = Math.round((utc(last) - start) / 86400000) + 1;
      return Array.from({ length: Math.max(0, count) }, (_, i) => new Date(start + i * 86400000).toISOString().slice(0, 10));
    }
    """
end

defmodule Pyro.Expr.Functions.DateMin do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :date_min,
    args: [days: {:list, :string}],
    returns: :string,
    doc: "The earliest of the days, or an empty string for none."

  examples [{[["2026-11-12", "2026-11-02", "2026-12-01"]], "2026-11-02"}, {[[]], ""}]

  # ISO days of four-digit years order as text.
  def elixir(days), do: Enum.min(days, fn -> "" end)

  def typescript,
    do: ~S"""
    (days: readonly string[]): string => days.reduce((min, d) => (min === "" || d < min ? d : min), "")
    """
end

defmodule Pyro.Expr.Functions.DateMax do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :date_max,
    args: [days: {:list, :string}],
    returns: :string,
    doc: "The latest of the days, or an empty string for none."

  examples [{[["2026-11-12", "2026-11-02", "2026-12-01"]], "2026-12-01"}, {[[]], ""}]

  # ISO days of four-digit years order as text.
  def elixir(days), do: Enum.max(days, fn -> "" end)

  def typescript,
    do: ~S"""
    (days: readonly string[]): string => days.reduce((max, d) => (d > max ? d : max), "")
    """
end
