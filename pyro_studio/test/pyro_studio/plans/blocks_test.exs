defmodule Pyro.Studio.Plans.BlocksTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Plans.Blocks

  @markdown """
  # Title

  First paragraph.

  ## Summary

  - one
  - two

  ```question
  Why?
  ```

  ## Summary
  """

  defp split(markdown \\ @markdown), do: Blocks.split(markdown, &"<r>#{&1}</r>")

  test "split/2 gives the top-level blocks with their lines, kinds and HTML" do
    blocks = split()

    assert Enum.map(blocks, & &1.kind) == [
             :heading,
             :block,
             :heading,
             :block,
             :question,
             :heading
           ]

    assert Enum.map(blocks, &{&1.first, &1.last}) ==
             [{1, 1}, {3, 3}, {5, 5}, {7, 8}, {10, 12}, {14, 14}]

    assert Enum.at(blocks, 3).source == "- one\n- two"
    assert %{question: "Why?", answer: nil, html: "<r>Why?</r>"} = Enum.at(blocks, 4)
  end

  test "a table is a :table block" do
    assert [%{kind: :block}, %{kind: :table, first: 3, last: 5, source: "| a |\n|---|\n| 1 |"}] =
             split("Text.\n\n| a |\n|---|\n| 1 |\n")
  end

  test "repeated heading ids are numbered" do
    render = &elem(MDEx.to_html(&1, extension: [header_id_prefix: ""]), 1)
    headings = @markdown |> Blocks.split(render) |> Enum.filter(&(&1.kind == :heading))
    assert Enum.map(headings, & &1.id) == ["title", "summary", "summary-1"]
  end

  test "locate/2 follows a block that moved, and refuses one that is gone or repeated" do
    block = Enum.at(split(), 1)
    assert Blocks.locate("Intro.\n\n" <> @markdown, block) == {:ok, 5, 5}

    assert Blocks.locate(String.replace(@markdown, "First paragraph.", "Changed."), block) ==
             :error

    # "## Summary" appears twice, so a shifted heading cannot be told apart.
    heading = Enum.at(split(), 2)
    assert Blocks.locate("x\n" <> @markdown, heading) == :error
  end

  test "replace/4 swaps lines, and an empty source deletes the block and a blank line" do
    assert Blocks.replace(@markdown, 3, 3, "New text.") =~ "# Title\n\nNew text.\n\n## Summary"
    assert Blocks.replace(@markdown, 3, 3, "") =~ "# Title\n\n## Summary\n"
    refute Blocks.replace(@markdown, 3, 3, "") =~ "\n\n\n"
    assert @markdown |> Blocks.replace(14, 14, "") |> String.ends_with?("```\n")
    assert Blocks.replace(@markdown, 1, 1, "# Title") == @markdown
  end
end
