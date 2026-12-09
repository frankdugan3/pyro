defmodule Pyro.Studio.Plans.TableTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Plans.Table

  defp parse!(markdown) do
    {:ok, table} = Table.parse(markdown)
    table
  end

  # The cells as MDEx renders them, to compare tables by what they show.
  defp rendered(markdown) do
    {:ok, html} = MDEx.to_html(markdown, extension: [table: true])
    html
  end

  describe "parse/1" do
    test "reads the header, the alignments and the rows" do
      table =
        parse!("""
        | Name | Status | Count | Note |
        |------|:-------|:-----:|-----:|
        | one  | *open* |   1   | `x`  |
        """)

      assert table == %Table{
               header: ["Name", "Status", "Count", "Note"],
               align: [:none, :left, :center, :right],
               rows: [["one", "*open*", "1", "`x`"]]
             }
    end

    test "reads rows without border pipes, and keeps inline Markdown as text" do
      assert parse!("a | b\n--- | ---\n**x** | [l](u)") ==
               %Table{header: ["a", "b"], align: [:none, :none], rows: [["**x**", "[l](u)"]]}
    end

    test "unescapes pipes, also inside code spans, and keeps other escapes" do
      table = parse!("| a | b |\n|---|---|\n| `x \\| y` | \\*not\\* \\| \\\\ |")
      assert table.rows == [["`x | y`", "\\*not\\* | \\\\"]]
    end

    test "a pipe after an escaped backslash ends the cell" do
      assert parse!("| a | b |\n|---|---|\n| x\\\\| y |").rows == [["x\\\\", "y"]]
    end

    test "pads short rows and drops cells past the header, as GFM does" do
      table = parse!("| a | b | c |\n|---|---|---|\n| 1 |\n| 1 | 2 | 3 | 4 |\n|   | 2 | |")
      assert table.rows == [["1", "", ""], ["1", "2", "3"], ["", "2", ""]]
    end

    test "a header-only table has no rows" do
      assert parse!("| a |\n| - |") == %Table{header: ["a"], align: [:none], rows: []}
    end

    test "refuses text that is not a table" do
      assert Table.parse("just text") == :error
      assert Table.parse("| a | b |\n| x | y |") == :error
      assert Table.parse("| a | b |\n|---|") == :error
    end
  end

  describe "to_markdown/1" do
    test "pads the columns, writes the alignments and escapes pipes" do
      table = %Table{
        header: ["Name", "Status", "N", "Note"],
        align: [:none, :left, :center, :right],
        rows: [["`a | b`", "open", "12", "x"], ["", "", "", ""]]
      }

      assert Table.to_markdown(table) ==
               """
               | Name     | Status |  N  | Note |
               | -------- | :----- | :-: | ---: |
               | `a \\| b` | open   | 12  |    x |
               |          |        |     |      |\
               """
    end

    test "keeps a pipe that is escaped already, and escapes one after \\\\" do
      table = %Table{header: ["a"], align: [:none], rows: [["x \\| y"], ["\\\\|"]]}
      assert Table.to_markdown(table) == "| a      |\n| ------ |\n| x \\| y |\n| \\\\\\|   |"
    end

    test "turns line breaks into spaces and trims the cells" do
      table = %Table{header: [" a "], align: [:none], rows: [["one\ntwo\r\n"]]}
      assert Table.to_markdown(table) == "| a       |\n| ------- |\n| one two |"
    end
  end

  describe "round trips" do
    @tables [
      """
      | Option | Meaning | Example |
      |:--|:-:|--:|
      | `a \\| b` | pipe in code | x \\| y |
      | short |
      | **bold** | [link](plans/pyro.md) | `` ` `` |
      | 1 | 2 | 3 | extra |
      """,
      "a | b\n--- | -\n\\\\| | \\*",
      "| Only |\n|---|",
      "| ü | 日本 |\n|---|---|\n| é | 語 |"
    ]

    test "a table written and read again is the same table, and renders the same" do
      for markdown <- @tables do
        table = parse!(markdown)
        written = Table.to_markdown(table)

        assert Table.parse(written) == {:ok, table}
        assert Table.to_markdown(parse!(written)) == written
        assert rendered(written) == rendered(markdown), "renders differently:\n#{markdown}"
      end
    end
  end

  describe "editing" do
    @table %Table{header: ["a", "b"], align: [:left, :right], rows: [["1", "2"], ["3", "4"]]}

    test "add_row/2 and remove_row/2" do
      assert Table.add_row(@table, 1).rows == [["1", "2"], ["", ""], ["3", "4"]]
      assert Table.add_row(@table, 2).rows == [["1", "2"], ["3", "4"], ["", ""]]
      assert Table.add_row(@table, 0).rows == [["", ""], ["1", "2"], ["3", "4"]]
      assert Table.remove_row(@table, 0).rows == [["3", "4"]]
    end

    test "add_column/2 and remove_column/2 keep the rows as wide as the header" do
      added = Table.add_column(@table, 1)
      assert added.header == ["a", "", "b"]
      assert added.align == [:left, :none, :right]
      assert added.rows == [["1", "", "2"], ["3", "", "4"]]

      assert Table.add_column(@table, 2).header == ["a", "b", ""]

      removed = Table.remove_column(@table, 0)
      assert removed == %Table{header: ["b"], align: [:right], rows: [["2"], ["4"]]}
      assert Table.remove_column(removed, 0) == removed
    end

    test "put_align/3" do
      assert Table.put_align(@table, 1, :center).align == [:left, :center]
    end

    test "merge_params/2 takes the form's cells and alignments" do
      params = %{
        "head" => %{"0" => "A"},
        "cell" => %{"1" => %{"1" => "four"}, "9" => %{"0" => "ignored"}},
        "align" => %{"0" => "center", "1" => "bogus"}
      }

      assert Table.merge_params(@table, params) ==
               %Table{
                 header: ["A", "b"],
                 align: [:center, :right],
                 rows: [["1", "2"], ["3", "four"]]
               }
    end
  end
end
