defmodule PyroManiac.LocalizeTest do
  # Without ash_localize (this project does not depend on it): a type made
  # as `AshLocalize.UnitType` makes one (the constraints `base_unit` and
  # `storage`) still has its meaning; other values format by their type.
  use ExUnit.Case, async: true

  alias PyroManiac.Localize

  doctest PyroManiac.Localize

  defmodule Liters do
    @moduledoc false
    use Ash.Type

    @impl true
    def constraints,
      do: [
        base_unit: [type: :string, default: "liter"],
        storage: [type: {:in, [:decimal, :float, :integer]}, default: :decimal]
      ]

    @impl true
    def storage_type(constraints), do: Keyword.get(constraints, :storage, :decimal)

    @impl true
    def cast_input(value, _constraints), do: Ash.Type.cast_input(:decimal, value, [])

    @impl true
    def cast_stored(value, _constraints), do: Ash.Type.cast_stored(:decimal, value, [])

    @impl true
    def dump_to_native(value, _constraints), do: Ash.Type.dump_to_native(:decimal, value, [])
  end

  test "a unit type has its meaning, its template type and its filter kind" do
    assert Localize.meaning(Liters) == {:unit, "liter"}
    assert Localize.meaning(Liters, base_unit: "milliliter") == {:unit, "milliliter"}
    assert PyroManiac.Types.type(Liters, []) == :decimal
    assert PyroManiac.Template.Ash.Schema.kind(Liters, []) == :number
  end

  test "other types have no meaning" do
    assert Localize.meaning(:string) == nil
    assert Localize.meaning({:array, Liters}) == nil
    assert Localize.template_type(:decimal) == nil
  end

  test "the presenter's options of a meaning" do
    assert Localize.present_options(:percent) == %{"type" => "percent"}
    assert Localize.present_options(:territory) == %{"type" => "territory"}
    assert Localize.present_options({:rating, 5}) == %{"type" => "rating", "outOf" => 5}
    assert Localize.present_options(nil) == nil
  end

  test "without ash_localize, an error's message has its values put in" do
    refute Localize.available?()

    assert Localize.translate_error({"at most %{max} of %{keys}", max: 2, keys: [:a, :b]}, "de") ==
             "at most 2 of a, b"

    assert Localize.translate_error(%{message: "is required", vars: []}, "de") == "is required"
  end
end
