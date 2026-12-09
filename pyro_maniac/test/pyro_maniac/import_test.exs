defmodule PyroManiac.ImportTest do
  @moduledoc false
  # A run of `PyroManiac.Import` on Postgres: each row is created, or fails,
  # on its own, also when a row breaks a unique identity of the batch.
  use PyroManiac.Test.ConnCase, async: false

  require Ash.Query

  alias Brewery.Supplier
  alias PyroManiac.Import

  setup do
    Ash.create!(Supplier, %{name: "Old Malt", code: "OLD"}, authorize?: false)
    :ok
  end

  defp codes, do: Supplier |> Ash.read!() |> Enum.map(& &1.code) |> Enum.sort()

  test "without upsert, a row of an existing identity fails and the others are created" do
    rows = [
      %{"name" => "Twice", "code" => "OLD"},
      %{"name" => "New Malt", "code" => "NEW"}
    ]

    assert {:ok, %{total: 2, ok: 1, errors: [%{row: 1, message: message}]}} =
             Import.run(Supplier, :create, rows, :run)

    assert message =~ "code"
    assert codes() == ["NEW", "OLD"]
  end

  test "a row that repeats the identity of an earlier row fails on its own" do
    rows = [
      %{"name" => "A", "code" => "A"},
      %{"name" => "B", "code" => "B"},
      %{"name" => "A again", "code" => "A"},
      %{"name" => "Old", "code" => "OLD"},
      %{"name" => "C", "code" => "C"}
    ]

    assert {:ok, %{total: 5, ok: 3, errors: [%{row: 3}, %{row: 4}]}} =
             Import.run(Supplier, :create, rows, :run)

    assert codes() == ["A", "B", "C", "OLD"]
  end

  test "with upsert, a row of an existing identity updates it, a new one is created" do
    rows = [
      %{"name" => "Renamed", "code" => "OLD"},
      %{"name" => "New Malt", "code" => "NEW"}
    ]

    assert {:ok, %{total: 2, ok: 2, errors: []}} =
             Import.run(Supplier, :create, rows, :run, upsert: :unique_code)

    assert codes() == ["NEW", "OLD"]

    assert %{name: "Renamed"} =
             Supplier |> Ash.Query.filter(code == "OLD") |> Ash.read_one!()
  end
end
