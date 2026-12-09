defmodule Pyro.Studio.Plans.Table do
  @moduledoc """
  A GitHub Flavored Markdown table as data, for the reader's table editor.

  A table is `%Table{header:, align:, rows:}`: the header cells, one
  alignment per column (`:none`, `:left`, `:center` or `:right`, from the
  delimiter row `---`, `:---`, `:---:`, `---:`) and the body rows. Every
  row has as many cells as the header.

  A cell holds its Markdown text, with its inline Markdown kept as text.
  Only the pipe escape is undone: `parse/1` reads `\\|` as `|` (also inside
  code spans, as GFM does), and `to_markdown/1` writes every `|` as `\\|`
  again. A `\\|` typed into a cell is taken as an escaped pipe too.

  `parse/1` follows GFM: a row with fewer cells than the header is padded
  with empty cells, and the cells past the header's count are dropped (GFM
  does not show them). So `parse(to_markdown(table)) == {:ok, table}`, and a
  table read and written without changes renders the same.

  The editing functions (`add_row/2`, `remove_row/2`, `add_column/2`,
  `remove_column/2`, `put_align/3`) keep the rows as wide as the header;
  `merge_params/2` takes the cells and alignments of the editor's form.
  """

  defstruct header: [""], align: [:none], rows: []

  @aligns [:none, :left, :center, :right]
  @align_names Map.new(@aligns, &{Atom.to_string(&1), &1})

  @doc "The alignments, in the order the editor shows them."
  def aligns, do: @aligns

  @doc """
  Parses the Markdown of a table: `{:ok, table}`, or `:error` when the text
  has no header row and delimiter row with the same number of cells.
  """
  def parse(markdown) when is_binary(markdown) do
    lines =
      markdown
      |> String.split(["\r\n", "\n", "\r"])
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    with [head, delimiter | body] <- lines,
         header = split_row(head),
         {:ok, align} <- delimiter_row(delimiter),
         true <- header != [] and length(header) == length(align) do
      count = length(header)

      {:ok,
       %__MODULE__{header: header, align: align, rows: Enum.map(body, &fit(split_row(&1), count))}}
    else
      _ -> :error
    end
  end

  defp delimiter_row(line) do
    cells = split_row(line)

    if cells != [] and Enum.all?(cells, &Regex.match?(~r/^:?-+:?$/, &1)),
      do: {:ok, Enum.map(cells, &align_of/1)},
      else: :error
  end

  defp align_of(cell) do
    case {String.starts_with?(cell, ":"), String.ends_with?(cell, ":")} do
      {true, true} -> :center
      {true, false} -> :left
      {false, true} -> :right
      {false, false} -> :none
    end
  end

  # The trimmed cells of a row. A pipe at the start or the end of the line
  # is a border; `\|` is a pipe in the cell; other escapes stay as they are.
  defp split_row(line) do
    cells = scan(line, [], [])
    cells = if String.starts_with?(line, "|"), do: tl(cells), else: cells
    cells = if cells != [] and List.last(cells) == "", do: Enum.drop(cells, -1), else: cells
    Enum.map(cells, &String.trim/1)
  end

  defp scan(<<"\\|", rest::binary>>, cells, cell), do: scan(rest, cells, [cell, ?|])
  defp scan(<<"\\", c, rest::binary>>, cells, cell), do: scan(rest, cells, [cell, ?\\, c])
  defp scan(<<"|", rest::binary>>, cells, cell), do: scan(rest, [cell_text(cell) | cells], [])
  defp scan(<<c, rest::binary>>, cells, cell), do: scan(rest, cells, [cell, c])
  defp scan(<<>>, cells, cell), do: Enum.reverse([cell_text(cell) | cells])

  defp cell_text(iodata), do: IO.iodata_to_binary(iodata)

  # A row as wide as the header: padded with empty cells, or cut.
  defp fit(cells, count) do
    cells
    |> Enum.take(count)
    |> then(&(&1 ++ List.duplicate("", count - length(&1))))
  end

  @doc """
  The table as Markdown: a pipe at both ends of every row, the columns
  padded to the same width, the cells' pipes escaped and their line breaks
  turned into spaces.
  """
  def to_markdown(%__MODULE__{header: header, align: align, rows: rows}) do
    count = length(header)

    cells =
      Enum.map([header | Enum.map(rows, &fit(&1, count))], fn row -> Enum.map(row, &escape/1) end)

    widths =
      cells
      |> Enum.zip_with(& &1)
      |> Enum.map(fn column -> column |> Enum.map(&String.length/1) |> Enum.max() |> max(3) end)

    [head | body] = Enum.map(cells, &row_line(&1, widths, align))
    delimiter = row_line(Enum.zip_with(widths, align, &dashes/2), widths, align)
    Enum.join([head, delimiter | body], "\n")
  end

  defp row_line(cells, widths, align) do
    padded =
      [cells, widths, align]
      |> Enum.zip_with(fn [cell, width, align] -> pad(cell, width, align) end)

    "| " <> Enum.join(padded, " | ") <> " |"
  end

  defp pad(text, width, :right), do: String.pad_leading(text, width)

  defp pad(text, width, :center) do
    gap = width - String.length(text)
    String.duplicate(" ", div(gap, 2)) <> text <> String.duplicate(" ", gap - div(gap, 2))
  end

  defp pad(text, width, _align), do: String.pad_trailing(text, width)

  defp dashes(width, :none), do: String.duplicate("-", width)
  defp dashes(width, :left), do: ":" <> String.duplicate("-", width - 1)
  defp dashes(width, :right), do: String.duplicate("-", width - 1) <> ":"
  defp dashes(width, :center), do: ":" <> String.duplicate("-", width - 2) <> ":"

  # One line, with every pipe escaped. A pipe after an odd number of
  # backslashes is escaped already.
  defp escape(text) do
    text = text |> String.replace(~r/\R/u, " ") |> String.trim()

    Regex.replace(~r/(\\*)\|/, text, fn _, slashes ->
      if rem(byte_size(slashes), 2) == 0, do: slashes <> "\\|", else: slashes <> "|"
    end)
  end

  @doc "Inserts an empty body row at `at` (`0` is the first; the row count appends)."
  def add_row(%__MODULE__{} = table, at) do
    row = List.duplicate("", length(table.header))
    %{table | rows: List.insert_at(table.rows, clamp(at, length(table.rows)), row)}
  end

  @doc "Removes body row `index` (0-based)."
  def remove_row(%__MODULE__{} = table, index),
    do: %{table | rows: List.delete_at(table.rows, index)}

  @doc "Inserts an empty column at `at` (`0` is the first; the column count appends)."
  def add_column(%__MODULE__{} = table, at) do
    at = clamp(at, length(table.header))

    %{
      table
      | header: List.insert_at(table.header, at, ""),
        align: List.insert_at(table.align, at, :none),
        rows: Enum.map(table.rows, &List.insert_at(&1, at, ""))
    }
  end

  @doc "Removes column `index` (0-based). The last column stays."
  def remove_column(%__MODULE__{header: [_]} = table, _index), do: table

  def remove_column(%__MODULE__{} = table, index) do
    %{
      table
      | header: List.delete_at(table.header, index),
        align: List.delete_at(table.align, index),
        rows: Enum.map(table.rows, &List.delete_at(&1, index))
    }
  end

  @doc "Sets the alignment of column `index`."
  def put_align(%__MODULE__{} = table, index, align) when align in @aligns,
    do: %{table | align: List.replace_at(table.align, index, align)}

  @doc """
  Takes the values of the editor's form: `"head" => %{"<column>" => text}`,
  `"cell" => %{"<row>" => %{"<column>" => text}}` and `"align" =>
  %{"<column>" => "none" | "left" | "center" | "right"}`. Cells and columns
  missing from `params` keep their value; unknown ones are ignored.
  """
  def merge_params(%__MODULE__{} = table, params) when is_map(params) do
    head = map_param(params, "head")
    cells = map_param(params, "cell")
    aligns = map_param(params, "align")

    %{
      table
      | header: merge_row(table.header, head),
        align:
          for(
            {align, c} <- Enum.with_index(table.align),
            do: Map.get(@align_names, aligns["#{c}"], align)
          ),
        rows:
          for(
            {row, r} <- Enum.with_index(table.rows),
            do: merge_row(row, map_param(cells, "#{r}"))
          )
    }
  end

  defp merge_row(row, values) do
    for {text, c} <- Enum.with_index(row) do
      case values["#{c}"] do
        value when is_binary(value) -> value
        _ -> text
      end
    end
  end

  defp map_param(params, key) do
    case params[key] do
      %{} = map -> map
      _ -> %{}
    end
  end

  defp clamp(at, max), do: at |> max(0) |> min(max)
end
