defmodule Brewery.BatchMonthTest do
  @moduledoc """
  The batches of this month and of the last one (`this_month`,
  `last_month`, `Brewery.Production.BrewedInMonth`), and Today's metric of
  the month's volume against the last month's, measured in one call of the
  aggregate action (`PyroManiac.Aggregate`, a measure's `read`).
  """
  use Brewery.DataCase, async: true

  alias Brewery.Factory
  alias Brewery.Production.Batch

  setup do
    admin = Factory.user(:admin)
    today = Date.utc_today()
    last = today |> Date.beginning_of_month() |> Date.shift(month: -1)
    now = Factory.batch(admin, %{brew_date: today, volume: 100})
    before = Factory.batch(admin, %{brew_date: last, volume: 80})
    %{admin: admin, now: now, before: before}
  end

  defp ids(action, actor) do
    Batch |> Ash.Query.for_read(action, %{}, actor: actor) |> Ash.read!() |> Enum.map(& &1.id)
  end

  test "this month's and last month's batches", %{admin: admin, now: now, before: before} do
    assert now.id in ids(:this_month, admin)
    refute before.id in ids(:this_month, admin)
    assert before.id in ids(:last_month, admin)
    refute now.id in ids(:last_month, admin)
  end

  test "the aggregate action measures the last month in the same call", %{admin: admin} do
    {:ok, %{points: points}} =
      Batch
      |> Ash.ActionInput.for_action(
        :pyro_maniac_aggregate_this_month,
        %{
          measures: [
            %{name: "value", kind: "count"},
            %{name: "previous", kind: "count", read: "last_month"}
          ]
        },
        actor: admin
      )
      |> Ash.run_action()

    value = fn name -> Enum.find_value(points, &(&1.measure == name && &1.value)) end
    assert value.("value") >= 1.0
    assert value.("previous") >= 1.0

    refute Ash.Resource.Info.action(Batch, :pyro_maniac_aggregate_board)
    refute Ash.Resource.Info.action(Batch, :pyro_maniac_export_late)
  end
end
