defmodule Pyro.DesignTest do
  use ExUnit.Case, async: true

  alias Pyro.Design.Color, as: C
  alias Pyro.Design.Value
  alias Pyro.Emitter.Tokens
  alias Pyro.IR.Design, as: D

  setup_all do
    %{design: Pyro.Design.load!("test/support/design.json")}
  end

  test "every theme resolves every role step", %{design: design} do
    for theme <- design.themes, role <- design.roles, step <- design.steps do
      assert %Color.Oklch{} = D.color(design, theme.name, role.name, step.name)
    end
  end

  test "contrast meets AA in every theme and mode", %{design: design} do
    for {{_theme, _mode}, colors} <- design.colors, role <- design.roles do
      assert C.contrast(colors[{role.name, :contrast}], colors[{role.name, :surface}]) >= 4.5
      assert C.contrast(colors[{role.name, :accent}], colors[{role.name, :surface}]) >= 3.0
    end
  end

  test "modes with ladder overrides get their own colors", %{design: design} do
    assert Map.has_key?(design.colors, {:light, {:contrast, :more}})
    more = D.color(design, :light, :neutral, :contrast, {:contrast, :more})
    standard = D.color(design, :light, :neutral, :contrast)
    assert more.l < standard.l
  end

  describe "tints" do
    test "a tint keeps its lightness and the hue, with less chroma than the ladder color",
         %{design: design} do
      for {theme, l} <- [light: 94, dark: 19] do
        subtle = D.color(design, theme, :primary, :subtle)
        ladder = C.step(design.roles |> Enum.find(&(&1.name == :primary)) |> Map.get(:seed), l)

        assert_in_delta subtle.l * 100, l, 0.01
        assert_in_delta subtle.h, 262, 3
        assert subtle.c < ladder.c
      end

      # The dark tints are dim: about a quarter of the chroma of the ladder color.
      assert D.color(design, :dark, :primary, :subtle).c < 0.03
      assert %D.Step{tint: {:accent, :surface}} = Enum.find(design.steps, &(&1.name == :subtle))
    end

    test "the steps that are not tints keep the ladder color", %{design: design} do
      seed = design.roles |> Enum.find(&(&1.name == :primary)) |> Map.get(:seed)
      assert D.color(design, :dark, :primary, :accent) == C.step(seed, 62)
      assert D.color(design, :dark, :primary, :surface) == C.step(seed, 14)
    end

    test "tint/4 is the color over the gray, and the ladder color out of its range" do
      seed = %Color.Oklch{l: 0.55, c: 0.16, h: 262.0}
      assert_in_delta C.tint(seed, 25, 62, 14).l, 0.25, 0.0001
      assert C.tint(seed, 14, 62, 14).c < 0.001
      assert C.tint(seed, 80, 62, 14) == C.step(seed, 80)
      assert C.tint_alpha(seed, 14, 62, 14) < 0.001
      assert C.tint_alpha(seed, 25, 62, 14) > 0.1 and C.tint_alpha(seed, 25, 62, 14) < 0.5
      assert C.tint_alpha(seed, 62, 62, 14) > 0.999
      assert C.tint_alpha(seed, 80, 62, 14) == nil
    end
  end

  test "space steps multiply the base", %{design: design} do
    assert {"3", {0.75, :rem}} in design.scales.space
  end

  test "the built-in fluid function is part of the design", %{design: design} do
    assert %D.Function{name: :fluid, builtin: true} = D.function(design, :fluid)
  end

  test "colors print as oklch" do
    assert C.to_css(%Color.Oklch{l: 0.5, c: 0.1, h: 30.0}) == "oklch(50% 0.1 30)"
  end

  test "preferences default to data attributes of the prefix", %{design: design} do
    assert D.preferences(design) == [
             %{
               name: "theme",
               attribute: "data-pyro-theme",
               default: "light",
               values: ["light", "dark", "system"]
             },
             %{
               name: "density",
               attribute: "data-pyro-density",
               default: "comfortable",
               values: ["comfortable", "compact"]
             },
             %{
               name: "contrast",
               attribute: "data-pyro-contrast",
               default: "system",
               values: ["system", "standard", "more"]
             }
           ]
  end

  test "a design can name the attribute of its themes and of each mode" do
    design = Pyro.Design.load!("test/support/elements_design.json")
    assert design.theme_attribute == "data-theme"
    assert Enum.map(design.modes, & &1.attribute) == ["data-dense", "data-pyro-contrast"]

    css =
      Tokens.css(%Pyro.IR.Library{
        module: nil,
        prefix: "pyro",
        design: design,
        components: []
      })

    assert css =~ ~s([data-theme="dark"] {)
    assert css =~ ~s([data-dense="compact"] {)
    assert css =~ ":root:not([data-pyro-contrast])"
    refute css =~ "data-pyro-theme"
  end

  describe "the design file" do
    @source File.read!("test/support/design.json")

    defp parse(fun) do
      {:ok, data} = Pyro.Design.decode(@source)
      data |> fun.() |> Pyro.Design.encode() |> Pyro.Design.parse("design.json")
    end

    test "it builds the same design as the file" do
      assert {:ok, design, []} = Pyro.Design.parse(@source, "test/support/design.json")
      assert design == Pyro.Design.load!("test/support/design.json")
      assert design.source == "test/support/design.json"
    end

    test "decode and encode keep the text" do
      {:ok, data} = Pyro.Design.decode(@source)
      assert Pyro.Design.encode(data) == @source
    end

    test "values read lengths, times, fluid values, easings and shadows" do
      assert Value.from_json("0.25rem") == {:ok, {0.25, :rem}}
      assert Value.from_json("120ms") == {:ok, {120, :ms}}
      assert Value.from_json("infinite") == {:ok, :infinite}
      assert Value.from_json("ease_in") == {:ok, :ease_in}

      assert Value.from_json(%{"fluid" => ["1rem", "2rem"]}) ==
               {:ok, {:fluid, {1, :rem}, {2, :rem}}}

      assert Value.from_json(%{"cubic_bezier" => [0.2, 0, 0, 1]}) ==
               {:ok, {:cubic_bezier, 0.2, 0, 0, 1}}

      assert Value.from_json([
               %{
                 "x" => 0,
                 "y" => "4px",
                 "blur" => "16px",
                 "spread" => 0,
                 "color" => %{"role" => "neutral", "step" => "contrast", "alpha" => 18}
               }
             ]) == {:ok, [{0, {4, :px}, {16, :px}, 0, {:neutral, :contrast, 18}}]}

      assert Value.from_json("4 px") == :error
      assert Value.from_json("4parsecs") == :error
      assert Value.from_json(%{"fluid" => ["1rem", 2]}) == :error
    end

    test "a failed check is a problem with its line, not an error" do
      assert {:ok, design, [problem | _]} =
               parse(fn data ->
                 update_in(data, ["ladder", "steps"], fn steps ->
                   Enum.map(steps, fn step ->
                     if step["name"] == "contrast", do: put_in(step["light"], 70), else: step
                   end)
                 end)
               end)

      assert problem[:code] == :design_contrast
      assert problem[:why] =~ "for :contrast on :surface"
      assert problem[:fix] =~ "set the light lightness of step :contrast to"
      assert Enum.find(design.steps, &(&1.name == :contrast)).light == 70
    end

    test "a wrong shape is an error that names the key" do
      assert {:error, opts} = parse(&put_in(&1["roles"], [%{"name" => "x", "seed" => "nope"}]))
      assert opts[:code] == :design_invalid_color
      assert opts[:why] =~ ~s(role :x has the seed "nope")

      assert {:error, opts} = parse(&put_in(&1["colours"], []))
      assert opts[:code] == :design_invalid
      assert opts[:why] =~ ~s(unknown key "colours")

      assert {:error, opts} = Pyro.Design.parse("{\n  \"prefix\": ", "design.json")
      assert opts[:why] =~ "is not valid JSON"
    end

    test "motion sets the public motion tokens from the design's roles and scales" do
      assert {:ok, design, _} =
               parse(&put_in(&1["motion"], %{"flash" => "danger", "slide_duration" => "fast"}))

      assert design.motion == [flash: "danger", slide_duration: "fast"]

      css =
        Tokens.css(%Pyro.IR.Library{module: nil, prefix: "pyro", design: design, components: []})

      assert css =~ "--pyro-motion-flash: var(--pyro-color-danger-accent);"
      assert css =~ "--pyro-motion-slide-duration: var(--pyro-duration-fast);"
      refute css =~ "--pyro-motion-flash-duration:"

      guidelines = Tokens.guidelines(design)
      assert guidelines =~ "- `--pyro-motion-flash-duration`: "
      assert guidelines =~ "(unset)"

      assert %{"motion" => %{"flash" => %{"$value" => "{color.danger.accent}"}}} =
               Tokens.dtcg(design)["sets"]["light"]

      # Unset: no declaration, only the comment that names them.
      assert {:ok, plain, _} = parse(& &1)
      assert plain.motion == []

      css =
        Tokens.css(%Pyro.IR.Library{module: nil, prefix: "pyro", design: plain, components: []})

      assert css =~ "/* motion: --pyro-motion-flash, --pyro-motion-flash-duration,"
      refute css =~ "--pyro-motion-flash:"

      assert {:error, opts} = parse(&put_in(&1["motion"], %{"slide_duration" => "slow"}))
      assert opts[:code] == :design_invalid
      assert opts[:why] =~ ~s(`motion.slide_duration` is "slow". It must name a duration)

      assert {:error, opts} = parse(&put_in(&1["motion"], %{"glow" => "info"}))
      assert opts[:why] =~ ~s(unknown key "glow")
    end

    test "a missing file is an error" do
      assert {:error, opts} = Pyro.Design.load("test/support/nope.json")
      assert opts[:why] =~ "cannot be read"
    end
  end

  test "fluid values print as clamp" do
    assert Value.to_css({:fluid, {0.5, :rem}, {0.75, :rem}}) ==
             "clamp(0.5rem, calc(0.4167rem + 0.4167vw), 0.75rem)"
  end
end
