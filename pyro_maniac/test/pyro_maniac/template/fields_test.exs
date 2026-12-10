defmodule PyroManiac.Template.Ash.FieldsTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Template.Ash.Fields

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      resource PyroManiac.Template.Ash.FieldsTest.Line
    end
  end

  defmodule Line do
    @moduledoc false
    # Labelled by a nullable `label` calculation of its own, as Brewery's
    # RecipeIngredient is.
    use Ash.Resource,
      domain: PyroManiac.Template.Ash.FieldsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [PyroManiac.Resource]

    pyro_maniac do
      default_label :label
    end

    attributes do
      uuid_primary_key :id
      attribute :name, :string, public?: true
      attribute :quantity, :integer, public?: true
    end

    calculations do
      calculate :label, :string, expr(name <> " (" <> type(quantity, :string) <> ")") do
        public? true
      end
    end

    actions do
      defaults [:read]
    end
  end

  describe "selection/2" do
    test "a resource labelled by its own nullable `label` selects that field once" do
      task = Task.async(fn -> Fields.selection(Line, [[:label]]) end)

      assert {:ok, selection} = Task.yield(task, 2_000) || Task.shutdown(task, :brutal_kill),
             "selecting the label did not finish"

      assert selection == ["id", "label"]
    end

    alias PyroManiac.Fixtures.Brew.Fermentation

    test "an embedded attribute selects the fields that the paths read of it" do
      assert Fields.selection(Fermentation, [[:readings, :gravity], [:readings, :checks, :note]]) ==
               ["id", %{"readings" => ["gravity", %{"checks" => ["note"]}]}]
    end

    test "an embedded attribute read whole selects its attributes, nested ones whole" do
      assert Fields.selection(Fermentation, [[:readings]]) == [
               "id",
               %{
                 "readings" => [
                   "gravity",
                   "takenOn",
                   "temperature",
                   %{"checks" => ["passed", "note"]}
                 ]
               }
             ]
    end

    test "a field read whole and read deeper selects all of it" do
      whole = [
        "id",
        %{"readings" => ["gravity", "takenOn", "temperature", %{"checks" => ["passed", "note"]}]}
      ]

      assert Fields.selection(Fermentation, [[:readings, :taken_on], [:readings]]) == whole
      assert Fields.selection(Fermentation, [[:readings], [:readings, :taken_on]]) == whole
    end

    test "a field read deeper only selects what it reads" do
      assert Fields.selection(Fermentation, [[:readings, :taken_on]]) ==
               ["id", %{"readings" => ["takenOn"]}]
    end

    test "a field read whole has all its fields in the record type" do
      assert {:map, fields} =
               Fields.record_type(Fermentation, [[:readings, :taken_on], [:readings]])

      assert {:optional, {:list, {:map, reading}}} = Keyword.fetch!(fields, :readings)
      assert Keyword.keys(reading) -- [:taken_on] != []
    end

    test "a map with `fields` constraints selects its fields" do
      assert Fields.selection(Fermentation, [[:totals, :days]]) ==
               ["id", %{"totals" => ["days", "abv"]}]
    end
  end
end
