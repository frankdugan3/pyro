defmodule PyroManiac.TypesTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Types

  test "Ash types as template types" do
    assert Types.type(Ash.Type.String) == :string
    assert Types.type(Ash.Type.Date) == :string
    assert Types.type(Ash.Type.Atom, one_of: [:a, :b]) == {:enum, [:a, :b]}
    assert {:enum, [_ | _]} = Types.type(Brewery.BatchStatus)
    assert Types.type(Ash.Type.Map) == nil
    assert Types.type({:array, Ash.Type.String}) == {:list, :string}
    assert Types.type({:array, Ash.Type.Map}) == nil
  end

  describe "embedded resources, typed maps and types of the app's own" do
    alias PyroManiac.Fixtures.Brew.{Fermentation, Reading, Summary}

    test "an embedded resource is a map of its fields, marked with its resource" do
      assert {:map, fields} = Types.type(Summary)
      assert {:optional, :integer} = Keyword.fetch!(fields, :readings)
      assert {:optional, :decimal} = Keyword.fetch!(fields, :final_gravity)
      assert {:enum, [Summary]} = Keyword.fetch!(fields, :__resource__)
    end

    test "a list of an embedded resource is a list of maps, nested lists too" do
      assert {:list, {:map, fields}} = Types.type({:array, Reading})
      assert Keyword.fetch!(fields, :taken_on) == :string
      assert {:optional, {:list, {:map, checks}}} = Keyword.fetch!(fields, :checks)
      assert Keyword.fetch!(checks, :passed) == :boolean
    end

    test "a map with `fields` constraints is a map of those fields" do
      fields = [days: [type: :integer, allow_nil?: false], abv: [type: :float]]

      assert Types.type(Ash.Type.Map, fields: fields) ==
               {:map, [days: :integer, abv: {:optional, :float}]}

      assert Types.type(Ash.Type.Map, fields: [raw: [type: :map]]) == nil
    end

    test "a type of the app's own is the type of its plain storage" do
      assert Types.type(PyroManiac.Fixtures.Brew.Celsius) == :decimal
    end

    test "a record's fields have its embedded records and typed maps" do
      fields = Types.record_fields(Fermentation)

      assert {:optional, {:list, {:map, _}}} = Keyword.fetch!(fields, :readings)
      assert {:optional, {:map, _}} = Keyword.fetch!(fields, :summary)

      assert {:optional, {:map, [days: :integer, abv: {:optional, :float}]}} =
               Keyword.fetch!(fields, :totals)
    end
  end

  test "the readable fields of a resource" do
    fields = Types.record_fields(Brewery.Batch)

    assert {:batch_number, _} = List.keyfind(fields, :batch_number, 0)
    assert {:status, {:enum, [_ | _]}} = List.keyfind(fields, :status, 0)
    refute Enum.any?(fields, fn {name, _} -> String.ends_with?(Atom.to_string(name), "!") end)
  end

  # `late?` is `isLate` in the client and in Pyro's emitters, so a template
  # reads it.
  test "a calculation with ? is a readable field" do
    fields = Types.record_fields(PyroManiac.Fixtures.Brew.Batch)
    assert {:late?, {:optional, :boolean}} = List.keyfind(fields, :late?, 0)
    assert Pyro.IR.Names.camel(:late?) == "isLate"
    assert Pyro.IR.Names.camel(:is_open?) == "isOpen"
  end

  test "the type at a path" do
    assert Types.path_type(Brewery.Batch, [:batch_number]) in [:string, {:optional, :string}]
    assert {:optional, _} = Types.path_type(Brewery.Batch, [:recipe, :name])
    assert Types.path_type(Brewery.Batch, [:nope]) == nil
  end
end
