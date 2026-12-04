defmodule Brewery.CellarTest do
  @moduledoc """
  The board of the cellar tasks: a lane with a limit (`wip_limit`) takes
  no more tasks than its limit through the move of a card
  (`PyroManiac.KanBan.LaneLimit`), and the board's lanes carry their limits.
  """
  use Brewery.DataCase, async: true

  alias Brewery.Factory
  alias Brewery.Production.{CellarStage, CellarTask}

  setup do
    admin = Factory.user(:admin)
    full = Ash.create!(CellarStage, %{name: "Full", wip_limit: 1}, actor: admin)
    open = Ash.create!(CellarStage, %{name: "Open"}, actor: admin)
    there = Ash.create!(CellarTask, %{title: "There", stage_id: full.id}, actor: admin)
    task = Ash.create!(CellarTask, %{title: "Moves", stage_id: open.id}, actor: admin)
    %{admin: admin, full: full, open: open, there: there, task: task}
  end

  test "a card does not move into a lane at its limit", %{admin: admin, full: full} = ctx do
    assert {:error, %Ash.Error.Invalid{} = error} =
             ctx.task
             |> Ash.Changeset.for_update(:move_card, %{stage_id: full.id}, actor: admin)
             |> Ash.update()

    assert Exception.message(error) =~ "the lane is full: it has its limit of 1 cards"

    # In its own lane, a card at the limit still moves.
    assert {:ok, _} =
             ctx.there
             |> Ash.Changeset.for_update(:move_card, %{stage_id: full.id, placement: :last},
               actor: admin
             )
             |> Ash.update()
  end

  test "a card of a full lane moves to another row of the same lane", %{admin: admin} = ctx do
    ana = Factory.staff(admin)

    assert {:ok, %{assignee_id: assignee_id}} =
             ctx.there
             |> Ash.Changeset.for_update(
               :move_card,
               %{stage_id: ctx.full.id, assignee_id: ana.id, placement: :last},
               actor: admin
             )
             |> Ash.update()

    assert assignee_id == ana.id
  end

  test "a card moves into a lane without a limit, or with room", %{admin: admin} = ctx do
    assert {:ok, %{stage_id: open_id}} =
             ctx.there
             |> Ash.Changeset.for_update(:move_card, %{stage_id: ctx.open.id}, actor: admin)
             |> Ash.update()

    assert open_id == ctx.open.id

    # Full is empty now: the task moves in.
    assert {:ok, _} =
             ctx.task
             |> Ash.Changeset.for_update(:move_card, %{stage_id: ctx.full.id}, actor: admin)
             |> Ash.update()
  end

  test "the board's lanes carry their limits", %{admin: admin, full: full, open: open} do
    {:ok, lanes} = PyroManiac.KanBan.Info.lanes(CellarTask, actor: admin)
    limits = Map.new(lanes, &{&1.value, &1.limit})

    assert limits[full.id] == 1
    assert limits[open.id] == nil
    assert PyroManiac.KanBan.Info.lane_limit(CellarTask, full.id) == 1
  end
end
