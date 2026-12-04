defmodule Pyro.Dsl.ErrorCodesTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Pyro.Errors
  alias Pyro.Dsl.Error

  @test_files Path.wildcard(Path.expand("../../**/*_test.exs", __DIR__))
  @lib_files Path.wildcard(Path.expand("../../../lib/**/*.ex", __DIR__))

  test "every error code has a test tagged with it" do
    tagged =
      @test_files
      |> Enum.flat_map(&Regex.scan(~r/@tag dsl_error: :([a-z_]+)/, File.read!(&1)))
      |> MapSet.new(fn [_, code] -> String.to_atom(code) end)

    missing =
      Error.codes()
      |> Map.keys()
      |> Enum.reject(&MapSet.member?(tagged, &1))
      |> Enum.sort()

    assert missing == [], "codes without a `@tag dsl_error:` test: #{inspect(missing)}"
  end

  test "every tagged code exists" do
    for file <- @test_files,
        [_, code] <- Regex.scan(~r/@tag dsl_error: :([a-z_]+)/, File.read!(file)) do
      assert Map.has_key?(Error.codes(), String.to_atom(code)),
             "#{file} tags the unknown code :#{code}"
    end
  end

  test "every raise site sets a code and a location" do
    for file <- @lib_files,
        source = File.read!(file),
        {start, _} <- :binary.matches(source, "Error.raise!("),
        call = binary_part(source, start, min(1200, byte_size(source) - start)) |> balanced(),
        not Regex.match?(~r/^Error.raise!\(\w+\)$/, call) do
      assert call =~ "code:", "#{Path.relative_to_cwd(file)}: a raise site has no `:code`"

      assert call =~ "location:",
             "#{Path.relative_to_cwd(file)}: a raise site has no `:location`:\n#{call}"
    end
  end

  test "documentation/errors.md is up to date" do
    path = Path.expand("../../../documentation/errors.md", __DIR__)
    assert File.read!(path) == Errors.render(), "run `mix pyro.errors`"
  end

  # Returns the text of the call up to its closing parenthesis.
  defp balanced(text) do
    text
    |> String.graphemes()
    |> Enum.reduce_while({0, []}, fn
      "(", {depth, acc} -> {:cont, {depth + 1, ["(" | acc]}}
      ")", {1, acc} -> {:halt, {0, [")" | acc]}}
      ")", {depth, acc} -> {:cont, {depth - 1, [")" | acc]}}
      c, {depth, acc} -> {:cont, {depth, [c | acc]}}
    end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.join()
  end
end
