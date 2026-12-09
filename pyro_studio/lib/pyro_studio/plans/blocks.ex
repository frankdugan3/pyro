defmodule Pyro.Studio.Plans.Blocks do
  @moduledoc """
  A plan as a list of top-level Markdown blocks, for the reader's block
  editing.

  `split/2` parses a document with MDEx and gives each top-level node as
  `%{index:, kind:, first:, last:, source:, html:, ...}`: its line range in
  the file (1-based, inclusive), its source text and its HTML. A heading
  also has `level` and `id`; a question (`Pyro.Studio.Plans.Question`) has
  `question` and `answer`. The kinds are `:heading`, `:question`, `:table`
  (a GFM table, which the reader edits as a grid) and `:block` (the rest).

  `replace/3` swaps a block's lines for new source, and an empty source
  deletes the block (and one blank line next to it). When the file changed
  since the blocks were taken, `locate/2` finds the block again by its
  source text, so an edit never lands on the wrong lines.
  """

  alias Pyro.Studio.Plans.Question

  @doc """
  The top-level blocks of `markdown`. `render` turns a Markdown string into
  HTML; each block is rendered on its own.
  """
  def split(markdown, render) when is_binary(markdown) and is_function(render, 1) do
    {:ok, doc} =
      MDEx.parse_document(markdown,
        extension: [
          table: true,
          tasklist: true,
          footnotes: true,
          alerts: true,
          strikethrough: true
        ]
      )

    lines = lines(markdown)

    doc.nodes
    |> Enum.filter(&match?(%{sourcepos: %MDEx.Sourcepos{}}, &1))
    |> Enum.with_index()
    |> Enum.map_reduce(%{}, fn {node, index}, seen ->
      {first, _} = node.sourcepos.start
      {last, _} = node.sourcepos.end
      last = max(last, first)
      source = lines |> Enum.slice((first - 1)..(last - 1)//1) |> Enum.join("\n")
      block = %{index: index, first: first, last: last, source: source}
      describe(node, block, render, seen)
    end)
    |> elem(0)
  end

  defp describe(%MDEx.Heading{level: level}, block, render, seen) do
    {html, id, seen} = unique_id(render.(block.source), seen)
    {Map.merge(block, %{kind: :heading, level: level, id: id, html: html}), seen}
  end

  defp describe(%MDEx.Table{}, block, render, seen),
    do: {Map.merge(block, %{kind: :table, html: render.(block.source)}), seen}

  defp describe(node, block, render, seen) do
    if Question.question?(node) do
      %{question: question, answer: answer} = Question.parse(node.literal)

      {Map.merge(block, %{
         kind: :question,
         question: question,
         answer: answer,
         html: render.(question)
       }), seen}
    else
      {Map.merge(block, %{kind: :block, html: render.(block.source)}), seen}
    end
  end

  # Each block renders alone, so MDEx cannot number repeated heading ids.
  # This gives the second "Summary" the id "summary-1", as MDEx would.
  defp unique_id(html, seen) do
    case Regex.run(~r/<h[1-6] id="([^"]*)"/, html, capture: :all_but_first) do
      [id] ->
        n = Map.get(seen, id, 0)
        unique = if n == 0, do: id, else: "#{id}-#{n}"

        html =
          if unique == id,
            do: html,
            else:
              html
              |> String.replace(~s(id="#{id}"), ~s(id="#{unique}"), global: false)
              |> String.replace(~s(href="##{id}"), ~s(href="##{unique}"), global: false)

        {html, unique, Map.put(seen, id, n + 1)}

      _ ->
        {html, nil, seen}
    end
  end

  @doc """
  Finds `block` in `markdown`: `{:ok, first, last}` with its current line
  range, or `:error` when its source is gone or appears more than once.
  The line range is tried first.
  """
  def locate(markdown, %{first: first, last: last, source: source}) do
    lines = lines(markdown)
    wanted = String.split(source, "\n")
    count = length(wanted)

    if Enum.slice(lines, (first - 1)..(last - 1)//1) == wanted do
      {:ok, first, last}
    else
      matches =
        for start <- 0..max(length(lines) - count, 0)//1,
            Enum.slice(lines, start, count) == wanted,
            do: start + 1

      case matches do
        [start] -> {:ok, start, start + count - 1}
        _ -> :error
      end
    end
  end

  @doc """
  Replaces lines `first..last` of `markdown` with `source`. An empty source
  deletes the lines and one blank line after them (or before them at the
  end of the file), so blank lines do not pile up.
  """
  def replace(markdown, first, last, source) do
    lines = lines(markdown)
    trailing? = String.ends_with?(markdown, "\n")
    {before, rest} = Enum.split(lines, first - 1)
    after_ = Enum.drop(rest, last - first + 1)
    source = String.trim(source, "\n")

    {before, after_, new} =
      if String.trim(source) == "" do
        case {after_, Enum.reverse(before)} do
          {["" | after_], _} -> {before, after_, []}
          {[], ["" | before_rev]} -> {Enum.reverse(before_rev), [], []}
          _ -> {before, after_, []}
        end
      else
        {before, after_, String.split(source, "\n")}
      end

    text = Enum.join(before ++ new ++ after_, "\n")
    if trailing? and text != "", do: text <> "\n", else: text
  end

  # The lines of a file, without the empty string that a final newline gives.
  defp lines(markdown) do
    markdown |> String.trim_trailing("\n") |> String.split("\n")
  end
end
