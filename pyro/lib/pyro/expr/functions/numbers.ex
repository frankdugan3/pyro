# The number functions of Expr. Each gives the same result in Elixir and
# in TypeScript: IEEE 754 division and truncation toward zero.

defmodule Pyro.Expr.Functions.PerMille do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :per_mille,
    args: [part: :float, whole: :float],
    returns: :integer,
    doc:
      "The share of `whole` that `part` is, in thousandths, from 0 to 1000 (truncated); 0 when `whole` is not positive. A bar's length, printed the same by both targets."

  examples [
    {[50, 100], 500},
    {[1.5, 4], 375},
    {[2, 3], 666},
    {[150, 100], 1000},
    {[-1, 100], 0},
    {[1, 0], 0}
  ]

  def elixir(part, whole) do
    cond do
      whole <= 0 or part <= 0 -> 0
      part >= whole -> 1000
      true -> trunc(part * 1000 / whole)
    end
  end

  def typescript,
    do:
      ~S{(part: number, whole: number): number => whole <= 0 || part <= 0 ? 0 : part >= whole ? 1000 : Math.trunc((part * 1000) / whole)}
end

defmodule Pyro.Expr.Functions.Sum do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :sum,
    args: [numbers: {:list, :integer}],
    returns: :integer,
    doc: "The sum of a list of integers, 0 for an empty list."

  examples [{[[1, 2, 3]], 6}, {[[]], 0}]

  def elixir(numbers), do: Enum.sum(numbers)

  def typescript,
    do: ~S{(numbers: readonly number[]): number => numbers.reduce((total, n) => total + n, 0)}
end

defmodule Pyro.Expr.Functions.NiceTicks do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :nice_ticks,
    args: [low: :float, high: :float, count: :integer],
    returns: {:list, :float},
    doc:
      "The ticks of a chart's axis from `low` to `high`: about `count` round values (a step of 1, 2, 2.5 or 5 times a power of ten), from the last one at or below `low` to the first one at or above `high`. Equal ends give a step around them."

  examples [
    {[0, 100, 5], [0.0, 25.0, 50.0, 75.0, 100.0]},
    {[3.9, 4.6, 5], [3.8, 4.0, 4.2, 4.4, 4.6]},
    {[0, 7, 5], [0.0, 2.0, 4.0, 6.0, 8.0]},
    {[-3, 5, 5], [-4.0, -2.0, 0.0, 2.0, 4.0, 6.0]},
    {[2, 2, 5], [1.0, 1.5, 2.0, 2.5, 3.0]},
    {[0, 0, 5], [0.0, 0.25, 0.5, 0.75, 1.0]}
  ]

  def elixir(low, high, count) do
    {low, high} =
      cond do
        high > low -> {low, high}
        low == 0 -> {0.0, 1.0}
        true -> {low - abs(low) / 2, high + abs(high) / 2}
      end

    raw = (high - low) / max(count - 1, 1)
    magnitude = :math.pow(10, Float.floor(:math.log10(raw)))
    fraction = raw / magnitude

    step =
      magnitude *
        cond do
          fraction <= 1 -> 1
          fraction <= 2 -> 2
          fraction <= 2.5 -> 2.5
          fraction <= 5 -> 5
          true -> 10
        end

    first = Float.floor(low / step + 1.0e-9)
    last = Float.ceil(high / step - 1.0e-9)

    for i <- trunc(first)..trunc(last)//1,
        do: Float.round(i * step * 1.0e6) / 1.0e6 + 0.0
  end

  def typescript,
    do: ~S"""
    (low: number, high: number, count: number): number[] => {
      if (!(high > low)) {
        if (low === 0) { low = 0; high = 1; } else { const l = low; low = l - Math.abs(l) / 2; high = high + Math.abs(high) / 2; }
      }
      const raw = (high - low) / Math.max(count - 1, 1);
      const magnitude = Math.pow(10, Math.floor(Math.log10(raw)));
      const fraction = raw / magnitude;
      const step = magnitude * (fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 2.5 ? 2.5 : fraction <= 5 ? 5 : 10);
      const first = Math.floor(low / step + 1e-9);
      const last = Math.ceil(high / step - 1e-9);
      const ticks: number[] = [];
      for (let i = first; i <= last; i++) ticks.push(Math.round(i * step * 1e6) / 1e6 + 0);
      return ticks;
    }
    """
end
