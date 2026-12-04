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
