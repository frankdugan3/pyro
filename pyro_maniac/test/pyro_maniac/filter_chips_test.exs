defmodule PyroManiac.FilterChipsTest do
  use ExUnit.Case, async: true

  alias PyroManiac.FilterChips

  @id "8b5e7a4e-8a0e-4d4f-9a52-3c0c3f4f0c11"

  test "each predicate of the top-level conjunction is a chip" do
    chips =
      FilterChips.chips(nil, Brewery.Ingredient, %{
        "name" => %{"contains" => "malt"},
        "or" => [%{"name" => %{"eq" => "a"}}, %{"name" => %{"eq" => "b"}}]
      })

    assert [
             %{kind: :predicate, path: [:name], operator: :contains, label: "Name", id: 0},
             %{kind: :group, label: "Custom filter", id: 1}
           ] = chips
  end

  test "a foreign key is a chip of the related records, with the label and link of its column" do
    columns = [%{source: [:supplier, :name], label: "Maker", link_to: {:page, :suppliers}}]

    [chip] = FilterChips.chips(columns, Brewery.Ingredient, %{"supplier_id" => %{"eq" => @id}})

    assert chip.record == {Brewery.Supplier, [@id]}
    assert chip.label == "Maker"
    assert chip.link_to == {:page, :suppliers}

    [chip] = FilterChips.chips(nil, Brewery.Ingredient, %{"supplier_id" => %{"eq" => @id}})
    assert chip.label == "Supplier Id"
    assert chip.link_to == nil
  end

  test "remove/2 gives the filter of the other chips" do
    chips =
      FilterChips.chips(nil, Brewery.Ingredient, %{
        "name" => %{"contains" => "malt"},
        "supplier_id" => %{"eq" => @id}
      })

    assert FilterChips.remove(chips, 0) == %{"supplier_id" => %{"eq" => @id}}
  end
end
