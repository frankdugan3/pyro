defmodule Brewery.Production.BrewedInMonth do
  @moduledoc """
  The batches brewed in a calendar month, `months_ago` months before the
  current one (0: this month), counted on each read (`Date.utc_today/0`).
  """
  use Ash.Resource.Preparation

  require Ash.Query

  @impl true
  def init(opts), do: {:ok, Keyword.put_new(opts, :months_ago, 0)}

  @impl true
  def prepare(query, opts, _context) do
    first = Date.utc_today() |> Date.beginning_of_month() |> Date.shift(month: -opts[:months_ago])
    next = Date.shift(first, month: 1)
    Ash.Query.filter(query, brew_date >= ^first and brew_date < ^next)
  end
end
