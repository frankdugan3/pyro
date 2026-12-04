defmodule PyroManiac.Solid.ClientTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Solid.Client
  alias PyroManiac.Solid.Test.{Batch, Recipe}

  test "field/2 gives the client name of a field" do
    assert Client.field(Batch, :batch_number) == "batchNumber"
    assert Client.field(Batch, :recipe_id) == "recipeId"
  end

  test "path/2 gives the client names along relationships" do
    assert Client.path(Batch, [:recipe, :batch_count]) == ["recipe", "batchCount"]
  end

  test "rpc_function/2 gives the generated function of an action" do
    assert Client.rpc_function(Batch, :read) == "listBatches"
    assert Client.rpc_function(Batch, :update) == "updateBatch"
    assert Client.rpc_function(Batch, :start_brewing) == "batchStartBrewing"
    assert Client.rpc_function(Batch, :no_such_action) == nil
  end

  describe "selection/2" do
    test "selects the fields, the primary key, and the relationships" do
      assert Client.selection(Batch, [[:batch_number], [:recipe, :name]]) == [
               "batchNumber",
               "id",
               %{"recipe" => ["id", "name"]}
             ]
    end

    test "a relationship alone selects the key and the label of the destination" do
      assert Client.selection(Batch, [[:recipe]]) == ["id", %{"recipe" => ["id", "name"]}]
    end

    test "leaves out the names that are not public fields" do
      assert Client.selection(Batch, [[:nope], [:recipe, :nope]]) == ["id", %{"recipe" => ["id"]}]
    end

    test "load_paths/1 reads an Ash load statement" do
      assert Client.load_paths([:a, {:b, :c}, d: [:e, f: [:g]]]) == [
               [:a],
               [:b],
               [:b, :c],
               [:d],
               [:d, :e],
               [:d, :f],
               [:d, :f, :g]
             ]
    end
  end

  describe "filter/2" do
    test "gives the client names of the fields and of the operators" do
      assert Client.filter(Batch, %{
               "and" => [
                 %{"brew_date" => %{"greater_than_or_equal" => "2026-01-01"}},
                 %{"recipe" => %{"batch_count" => %{"less_than" => 3}}},
                 %{"not" => %{"status" => %{"eq" => "complete"}}},
                 %{"notes" => %{"is_nil" => true}}
               ]
             }) == %{
               "and" => [
                 %{"brewDate" => %{"greaterThanOrEqual" => "2026-01-01"}},
                 %{"recipe" => %{"batchCount" => %{"lessThan" => 3}}},
                 %{"not" => [%{"status" => %{"eq" => "complete"}}]},
                 %{"notes" => %{"isNil" => true}}
               ]
             }
    end

    # AshTypescript reads the names of a filter and a sort with the input
    # formatter only: `isLate` (the name of the field in the records) would
    # ask for `is_late`. The request names the field of Ash.
    test "a field with `?`: the name of Ash in a filter and a sort, `is_` in the records" do
      assert Client.field(Batch, :late?) == "isLate"
      assert Client.filter(Batch, %{"late?" => %{"eq" => true}}) == %{"late?" => %{"eq" => true}}

      assert Client.filter(Batch, %{
               "recipe" => %{"batch_count" => %{"eq" => 1}},
               "late?" => %{"eq" => false}
             }) ==
               %{"recipe" => %{"batchCount" => %{"eq" => 1}}, "late?" => %{"eq" => false}}

      assert Client.sort(Batch, "-late?,brew_date") == ["-late?", "brewDate"]

      assert %{late?: %{eq: true}} =
               AshTypescript.FieldFormatter.parse_input_fields(
                 %{"late?" => %{"eq" => true}},
                 :camel_case
               )
    end

    test "nil is no filter" do
      assert Client.filter(Batch, nil) == nil
    end
  end

  test "load_allowed?/2 follows the allowed_loads and the denied_loads of an rpc action" do
    assert Client.load_allowed?(nil, [:photos, :blob])
    assert Client.load_allowed?(%{allowed_loads: nil, denied_loads: nil}, [:photos, :blob])

    only_photos = %{allowed_loads: [:photos], denied_loads: nil}
    assert Client.load_allowed?(only_photos, [:photos])
    refute Client.load_allowed?(only_photos, [:photos, :blob])

    assert Client.load_allowed?(%{allowed_loads: [photos: [:blob]], denied_loads: nil}, [
             :photos,
             :blob
           ])

    refute Client.load_allowed?(%{allowed_loads: nil, denied_loads: [:photos]}, [:photos, :blob])
    assert Client.load_allowed?(%{allowed_loads: nil, denied_loads: [:batches]}, [:photos, :blob])
  end

  test "sort/2 gives the client names, with the prefixes" do
    assert Client.sort(Batch, "-brew_date,++recipe.name,batch_number") == [
             "-brewDate",
             "++recipe.name",
             "batchNumber"
           ]

    assert Client.sort(Recipe, nil) == nil
  end
end
