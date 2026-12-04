defmodule Pyro.Design.ValuesTest do
  # The documentation of design values, the system theme, icons, concept
  # sizes and states, and literal concept options.
  use ExUnit.Case, async: true

  alias Pyro.Design.Concepts
  alias Pyro.Emitter.Tokens
  alias Pyro.IR.Design, as: D

  @source File.read!("test/support/design.json")

  defp parse(fun) do
    # Plain maps, so the tests can use `Map` on them.
    @source
    |> Jason.decode!()
    |> fun.()
    |> Pyro.Design.encode()
    |> Pyro.Design.parse("design.json")
  end

  defp update_list(data, key, fun), do: update_in(data, [key], &Enum.map(&1, fun))

  defp design, do: Pyro.Design.load!("test/support/design.json")

  describe "documentation" do
    test "steps, scales and scale entries carry their documentation" do
      design = design()
      surface = Enum.find(design.steps, &(&1.name == :surface))
      assert surface.description == "The surface step."
      assert design.scale_docs.radius.description == "The radius scale."
      assert design.entry_docs[{:radius, "control"}].description == "The control value."
      assert {"control", {0.375, :rem}} in design.scales.radius
    end

    test "a step, a separation, an entry or a size with no description is a problem" do
      assert {:ok, _design, problems} =
               parse(fn data ->
                 data
                 |> update_in(["ladder", "steps"], fn [first | rest] ->
                   [Map.delete(first, "description") | rest]
                 end)
                 |> update_in(["scales", "radius", "control"], &Map.delete(&1, "description"))
               end)

      whys =
        problems |> Enum.filter(&(&1[:code] == :missing_documentation)) |> Enum.map(& &1[:why])

      assert "step :surface has no description." in whys
      assert ~s(entry "control" of scale :radius has no description.) in whys
    end

    test "a scale entry that is not an object is an error with a fix" do
      assert {:error, opts} = parse(&put_in(&1, ["scales", "radius", "control"], "0.375rem"))
      assert opts[:code] == :design_invalid
      assert opts[:why] =~ "`scales.radius.control` must be an object with a `value`"
      assert opts[:fix] =~ ~s({"value": "0.375rem", "description")
    end

    test "tokens.css has a comment before each documented custom property" do
      css =
        Tokens.css(%Pyro.IR.Library{
          module: Test,
          prefix: "pyro",
          design: design(),
          components: []
        })

      assert css =~ "/* radius: The radius scale. */"
      assert css =~ "/* The control value. */\n    --pyro-radius-control:"
      assert css =~ "/* neutral surface: The surface step. */"
    end

    test "the DTCG export and the guidelines have the descriptions" do
      dtcg = Tokens.dtcg(design())
      [set | _] = Map.values(dtcg["sets"])
      assert set["radius"]["$description"] == "The radius scale."
      assert set["radius"]["control"]["$description"] == "The control value."
      assert set["color"]["neutral"]["surface"]["$description"] == "The surface step."

      md = Tokens.guidelines(design())
      assert md =~ "## Ladder steps"
      assert md =~ "- `surface`: The surface step."
      assert md =~ "- `--radius(control)`: The control value. (`0.375rem`)"
      assert md =~ "- `control sm`: A small control."
      assert md =~ "- `plus`: Adds an item."
    end
  end

  describe "the system theme" do
    defp system(data) do
      data
      |> Map.put("default_theme", "system")
      |> update_list("themes", &Map.delete(&1, "default"))
    end

    test "the theme preference defaults to system, and :root follows the platform" do
      assert {:ok, design, []} = parse(&system/1)
      assert D.system_default?(design)
      assert D.default_theme(design).ladder == :light

      [theme | _] = D.preferences(design)
      assert theme.default == "system"

      css =
        Tokens.css(%Pyro.IR.Library{module: Test, prefix: "pyro", design: design, components: []})

      assert css =~ ":root {\n    color-scheme: light dark;"
      assert css =~ ~s([data-pyro-theme="light"] {\n    color-scheme: light;)
    end

    test "a system default with a default theme is an error" do
      assert {:error, opts} = parse(&Map.put(&1, "default_theme", "system"))
      assert opts[:code] == :design_default_theme
      assert opts[:why] =~ "is also marked as the default"
    end

    test "another default_theme value is an error" do
      assert {:error, opts} = parse(&Map.put(&1, "default_theme", "dark"))
      assert opts[:why] =~ ~s(`default_theme` is "dark")
    end
  end

  describe "icons" do
    test "the design reads its icons" do
      assert %{"plus" => %{path: "M12 5v14M5 12h14", description: "Adds an item."}} =
               design().icons
    end

    test "an icon with no path is an error" do
      assert {:error, opts} = parse(&put_in(&1, ["icons", "plus"], %{"description" => "x"}))
      assert opts[:why] =~ ~s(icon "plus" has the path nil)
    end
  end

  describe "concepts" do
    defp control, do: D.concept(design(), :control)

    test "a size sets private properties that the owned declarations read" do
      [base | _] = rules = Concepts.rules(design(), control(), :base, %{size: {:attr, "size"}})
      decls = Map.new(base.declarations, &{&1.property, &1.value})
      assert decls["--_control-block-size"] == "var(--pyro-size-control)"
      assert decls["min-block-size"] == "var(--_control-block-size)"
      assert decls["--_control-padding-inline"] == "var(--pyro-inset-control)"
      assert decls["padding-inline"] == "var(--_control-padding-inline)"

      sm = Enum.find(rules, &match?([%{host: [{:attr, "size", "sm"}]}], &1.selectors))

      assert Enum.map(sm.declarations, & &1.property) == [
               "--_control-block-size",
               "--_control-padding-inline"
             ]

      assert "padding-inline" in Concepts.owned_properties(control())
    end

    test "a literal variant and size give one look with no attribute" do
      rules =
        Concepts.rules(design(), control(), :close, %{
          variant: {:literal, :ghost},
          size: {:literal, :sm}
        })

      refute Enum.any?(rules, fn r ->
               Enum.any?(r.selectors, &(&1.host != [] and &1.host != nil))
             end)

      [base | _] = rules
      assert Enum.any?(base.declarations, &(&1.property == "--_control-padding-inline"))
    end

    test "pressed, selected and expanded match their aria attribute" do
      rules = Concepts.rules(design(), control(), :base, %{})

      assert Enum.any?(rules, fn r ->
               Enum.any?(
                 r.selectors,
                 &(&1.pseudos == [
                     ~s|:is([aria-pressed="true"]):not(:disabled, [aria-disabled="true"])|
                   ])
               )
             end)
    end
  end
end
