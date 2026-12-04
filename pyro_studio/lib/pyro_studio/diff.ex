defmodule Pyro.Studio.Diff do
  @moduledoc """
  Unified diffs of two texts, line by line, with three lines of context.
  """

  @context 3

  @doc "Returns a unified diff, or an empty string when the texts are equal."
  def unified(old, new, path \\ "file", context \\ @context) do
    if old == new do
      ""
    else
      old_lines = split(old)
      new_lines = split(new)

      ops =
        old_lines
        |> List.myers_difference(new_lines)
        |> Enum.flat_map(fn {op, lines} -> Enum.map(lines, &{op, &1}) end)

      hunks = hunks(number(ops), context)
      header = "--- a/#{path}\n+++ b/#{path}\n"
      header <> Enum.map_join(hunks, "", &render_hunk/1)
    end
  end

  defp split(""), do: []

  defp split(text) do
    lines = String.split(text, "\n")
    if List.last(lines) == "", do: Enum.drop(lines, -1), else: lines
  end

  # Tags each op with its 1-based old and new line numbers.
  defp number(ops) do
    {numbered, _} =
      Enum.map_reduce(ops, {1, 1}, fn
        {:eq, line}, {o, n} -> {{:eq, line, o, n}, {o + 1, n + 1}}
        {:del, line}, {o, n} -> {{:del, line, o, n}, {o + 1, n}}
        {:ins, line}, {o, n} -> {{:ins, line, o, n}, {o, n + 1}}
      end)

    numbered
  end

  defp hunks(ops, context) do
    indexed = Enum.with_index(ops)
    changes = for {{op, _, _, _}, i} <- indexed, op != :eq, do: i
    last = length(ops) - 1

    changes
    |> Enum.map(fn i -> {max(i - context, 0), min(i + context, last)} end)
    |> Enum.reduce([], fn
      {s, e}, [{ps, pe} | rest] when s <= pe + 1 -> [{ps, max(pe, e)} | rest]
      range, acc -> [range | acc]
    end)
    |> Enum.reverse()
    |> Enum.map(fn {s, e} -> Enum.slice(ops, s..e//1) end)
  end

  defp render_hunk([{_, _, o, n} | _] = ops) do
    old_count = Enum.count(ops, fn {op, _, _, _} -> op != :ins end)
    new_count = Enum.count(ops, fn {op, _, _, _} -> op != :del end)
    old_start = if old_count == 0, do: o - 1, else: o
    new_start = if new_count == 0, do: n - 1, else: n

    body =
      Enum.map_join(ops, "", fn
        {:eq, line, _, _} -> " " <> line <> "\n"
        {:del, line, _, _} -> "-" <> line <> "\n"
        {:ins, line, _, _} -> "+" <> line <> "\n"
      end)

    "@@ -#{old_start},#{old_count} +#{new_start},#{new_count} @@\n" <> body
  end
end
