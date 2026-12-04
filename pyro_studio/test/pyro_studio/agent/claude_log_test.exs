defmodule Pyro.Studio.Agent.ClaudeLogTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Agent.ClaudeLog

  @moduletag :tmp_dir

  defp write(tmp, entries) do
    path = Path.join(tmp, "session.jsonl")
    File.write!(path, Enum.map_join(entries, "\n", &Jason.encode!/1) <> "\n")
    path
  end

  defp call(input, read, write, output, opts \\ []) do
    Map.merge(
      %{
        "type" => "assistant",
        "message" => %{
          "usage" => %{
            "input_tokens" => input,
            "cache_read_input_tokens" => read,
            "cache_creation_input_tokens" => write,
            "output_tokens" => output
          }
        }
      },
      Map.new(opts)
    )
  end

  test "the path is the project's session log" do
    assert ClaudeLog.path("/home/u/.claude", "/home/u/git/pyro", "abc") ==
             "/home/u/.claude/projects/-home-u-git-pyro/abc.jsonl"

    assert ClaudeLog.path(nil, "/x", "abc") == nil
  end

  test "the context is the last call's input and output, not a sum", %{tmp_dir: tmp} do
    path =
      write(tmp, [
        call(10, 90_000, 1_000, 500),
        %{"type" => "user", "message" => %{"content" => "hi"}},
        call(2, 100_000, 300, 700),
        call(5, 1, 1, 1, isSidechain: true),
        %{"type" => "cost-state", "totalCostUSD" => 1.5}
      ])

    assert ClaudeLog.read(path) == %{used: 101_002, cost: 1.5}
  end

  test "after a compaction the context is what it left", %{tmp_dir: tmp} do
    path =
      write(tmp, [
        call(2, 900_000, 300, 700),
        %{
          "type" => "system",
          "subtype" => "compact_boundary",
          "compactMetadata" => %{"postTokens" => 10_595}
        }
      ])

    assert ClaudeLog.read(path) == %{used: 10_595, cost: nil}
  end

  test "a missing log reads as nil", %{tmp_dir: tmp} do
    assert ClaudeLog.read(Path.join(tmp, "none.jsonl")) == nil
  end
end
