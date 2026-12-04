defmodule Pyro.Dsl.DesignErrorsTest do
  # One test for each DSL error of a design file. Each test changes the
  # test design (`test/support/design.json`) and reads it with
  # `Pyro.Design.parse/2`, which returns the error data with its code;
  # `Pyro.Design.load!/1` raises the same data as a DSL error.
  use ExUnit.Case, async: true

  alias Pyro.Dsl.Error

  @design Path.expand("../../support/design.json", __DIR__)

  # The test design, changed by `fun`, as the text of a design file.
  defp text(fun) do
    @design
    |> File.read!()
    |> Jason.decode!()
    |> fun.()
    |> Jason.encode!(pretty: true)
  end

  # The error data, from the build or the checks, with the code `code`.
  defp problem(fun, code) do
    case Pyro.Design.parse(text(fun), "design.json") do
      {:error, opts} ->
        assert opts[:code] == code, "expected #{code}, got: #{inspect(opts)}"
        opts

      {:ok, _design, problems} ->
        found = Enum.find(problems, &(&1[:code] == code))
        assert found, "expected a #{code} problem, got: #{inspect(problems)}"
        found
    end
  end

  defp message(opts), do: opts |> Error.build() |> Exception.message()

  defp update_named(list, name, fun),
    do: Enum.map(list, &if(&1["name"] == name, do: fun.(&1), else: &1))

  defp step(data, name, column, value),
    do:
      update_in(
        data,
        ["ladder", "steps"],
        &update_named(&1, name, fn s -> %{s | column => value} end)
      )

  test "the test design has no problems" do
    assert {:ok, _design, []} = Pyro.Design.parse(text(& &1), "design.json")
  end

  describe "design_invalid" do
    @tag dsl_error: :design_invalid
    test "a design file is valid JSON" do
      assert {:error, opts} = Pyro.Design.parse("{\n  \"prefix\": \"pyro\",\n}", "design.json")
      assert opts[:code] == :design_invalid
      assert message(opts) =~ "the design file design.json is not valid JSON"
    end

    @tag dsl_error: :design_invalid
    @tag :tmp_dir
    test "a component's design file exists, and `load!/1` raises the error", %{tmp_dir: dir} do
      path = Path.join(dir, "design.json")
      File.write!(path, "[")

      e = assert_raise Spark.Error.DslError, fn -> Pyro.Design.load!(path) end
      assert Error.code(e) == :design_invalid
      assert e.message =~ "is not valid JSON"

      missing = Path.join(dir, "missing.json")

      source = """
      defmodule Pyro.Dsl.DesignErrorsTest.C#{System.unique_integer([:positive])} do
        use Pyro.Component, design: #{inspect(missing)}

        component :c do
          description "C."
          guide "C."
          template ~PYRO"<div>x</div>"
        end
      end
      """

      e =
        try do
          ExUnit.CaptureIO.capture_io(:stderr, fn ->
            Code.compile_string(source, "design_errors_test.ex")
          end)

          flunk("expected a DSL error")
        rescue
          e in Spark.Error.DslError -> e
        end

      assert Error.code(e) == :design_invalid
      assert e.message =~ "the design file #{inspect(missing)} does not exist."
    end
  end

  @tag dsl_error: :design_invalid_color
  test "a role's seed is a color" do
    opts =
      problem(
        fn data ->
          update_in(
            data,
            ["roles"],
            &update_named(&1, "danger", fn r -> %{r | "seed" => %{"l" => "x"}} end)
          )
        end,
        :design_invalid_color
      )

    assert opts[:path] == [:roles, :danger, :seed]
    assert message(opts) =~ ~r/role :danger has the seed .*"l", "x".*, which is not a color\./
  end

  @tag dsl_error: :design_unknown_role
  test "an intent uses a role of the design" do
    opts =
      problem(
        fn data ->
          update_in(
            data,
            ["intents"],
            &update_named(&1, "destroy", fn i -> %{i | "role" => "dangr"} end)
          )
        end,
        :design_unknown_role
      )

    assert message(opts) =~ "intent :destroy uses the unknown role :dangr."
    assert message(opts) =~ ":danger"
  end

  @tag dsl_error: :design_unknown_step
  test "a separation uses steps of the ladder" do
    opts =
      problem(
        fn data ->
          update_in(data, ["ladder", "separate"], fn [first | rest] ->
            [%{first | "steps" => first["steps"] ++ ["hovr"]} | rest]
          end)
        end,
        :design_unknown_step
      )

    assert message(opts) =~ "`separate` uses the unknown step :hovr."
  end

  @tag dsl_error: :design_default_theme
  test "a design has exactly one default theme" do
    opts =
      problem(
        fn data ->
          update_in(
            data,
            ["themes"],
            &update_named(&1, "dark", fn t -> Map.put(t, "default", true) end)
          )
        end,
        :design_default_theme
      )

    assert message(opts) =~ "the design has 2 default themes. It needs exactly one."
    assert opts[:path] == [:themes, :dark]

    opts =
      problem(
        fn data ->
          update_in(data, ["themes"], &Enum.map(&1, fn t -> Map.delete(t, "default") end))
        end,
        :design_default_theme
      )

    assert message(opts) =~ "the design has no default theme."
  end

  @tag dsl_error: :design_separation
  test "steps that appear together differ in lightness" do
    opts = problem(&step(&1, "zebra", "light", 98), :design_separation)

    assert message(opts) =~
             "in the light column, steps :surface (99) and :zebra (98) differ by 1. They need a difference of at least 2."
  end

  @tag dsl_error: :design_contrast
  test "text meets the contrast ratio on every fill" do
    opts = problem(&step(&1, "contrast", "light", 70), :design_contrast)

    assert message(opts) =~ "in theme :light"
    assert message(opts) =~ "for :contrast on :surface. It needs 4.50:1."
    assert opts[:path] == [:ladder, :steps, :contrast, :light]
  end

  @tag dsl_error: :missing_documentation
  test "every role has a description and a guide" do
    opts =
      problem(
        fn data ->
          update_in(
            data,
            ["roles"],
            &update_named(&1, "primary", fn r -> Map.delete(r, "guide") end)
          )
        end,
        :missing_documentation
      )

    assert message(opts) =~ "role :primary has no guide."
  end
end
