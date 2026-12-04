defmodule Brewery.IngredientCategoryTest do
  @moduledoc """
  The tree of the ingredient categories: a move takes a category into
  another parent (`PyroManiac.Ordering.Reparent`), never into itself or
  one of its descendants.
  """
  use Brewery.DataCase, async: true

  alias Brewery.Factory
  alias Brewery.Production.IngredientCategory

  setup do
    admin = Factory.user(:admin)
    malts = Ash.create!(IngredientCategory, %{name: "Malts"}, actor: admin)
    base = Ash.create!(IngredientCategory, %{name: "Base", parent_id: malts.id}, actor: admin)
    pils = Ash.create!(IngredientCategory, %{name: "Pilsner", parent_id: base.id}, actor: admin)
    hops = Ash.create!(IngredientCategory, %{name: "Hops"}, actor: admin)
    %{admin: admin, malts: malts, base: base, pils: pils, hops: hops}
  end

  defp move(record, target, placement, actor) do
    record
    |> Ash.Changeset.for_update(:move, %{target_id: target.id, placement: placement},
      actor: actor
    )
    |> Ash.update()
  end

  test "a category moves into another", %{admin: admin} = ctx do
    assert {:ok, %{parent_id: parent_id}} = move(ctx.hops, ctx.pils, :inside, admin)
    assert parent_id == ctx.pils.id
  end

  test "a category does not move into itself or a descendant", %{admin: admin} = ctx do
    for {target, placement} <- [{ctx.malts, :inside}, {ctx.pils, :inside}, {ctx.pils, :after}] do
      assert {:error, error} = move(ctx.malts, target, placement, admin)
      assert Exception.message(error) =~ "a record cannot move into itself"
    end
  end
end
