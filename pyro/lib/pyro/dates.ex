defmodule Pyro.Dates do
  @moduledoc """
  The ISO-day arithmetic of the generated code and of the controllers, in
  one place: `dateAdd(day, n)` (days) and `dateAddMonths(day, n)` (the
  same day of the month `n` months away, or that month's last day), on
  `YYYY-MM-DD` strings in UTC.

  A component gets it as `<file>.dates.ts` when a `scroll_range` needs it
  or its controller imports it:

      import { dateAdd } from "./gantt.dates";

  Solid imports the module; LiveView's colocated hook inlines it once,
  before the generated code and the controller that call it.
  """

  @doc "True when a controller's source imports the module."
  def imported?(nil), do: false
  def imported?(source), do: Regex.match?(~r/from "\.\/[\w-]+\.dates";/, source)

  @doc "The TypeScript."
  def source do
    """
    // ISO days, in UTC (`Pyro.Dates`).
    const dateUtcOf = (day: string): [number, number, number] => {
      const [y, m, d] = day.split("-").map(Number);
      return [y, m - 1, d];
    };

    // The day `n` days after `day` (before it, for a negative `n`).
    export function dateAdd(day: string, n: number): string {
      const [y, m, d] = dateUtcOf(day);
      return new Date(Date.UTC(y, m, d + n)).toISOString().slice(0, 10);
    }

    // The same day of the month `n` months away, or that month's last day.
    export function dateAddMonths(day: string, n: number): string {
      const [y, m, d] = dateUtcOf(day);
      const last = new Date(Date.UTC(y, m + n + 1, 0)).getUTCDate();
      return new Date(Date.UTC(y, m + n, Math.min(d, last))).toISOString().slice(0, 10);
    }
    """
  end
end
