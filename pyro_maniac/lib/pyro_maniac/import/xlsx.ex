defmodule PyroManiac.Import.Xlsx do
  @moduledoc """
  The cells of the first sheet of an XLSX workbook, as text, for an import
  (`PyroManiac.Import`). An XLSX file is a zip of XML parts: the workbook
  names its sheets, the shared strings hold the texts, and the styles say
  which numbers are dates. No dependency: `:zip` and `:xmerl`'s SAX parser
  (entities are refused).

  Each row is a list of strings, as a CSV gives them: a text as it is, a
  number in its shortest form (`12.5`, `3`), a boolean `true` or `false`,
  a date `2026-04-01` (a date with a time `2026-04-01T08:30:00`), an empty
  cell `""`. Trailing empty cells and empty rows are dropped.
  """
  @moduledoc group: "PyroManiac"

  # A workbook larger than this, unzipped, is refused (a zip bomb).
  @max_size 50_000_000

  # The built-in number formats that are dates (ECMA-376, 18.8.30).
  @date_formats Enum.concat([14..22, 27..36, 45..47, 50..58])

  @doc """
  The rows of the first sheet of an XLSX `binary`: `{:ok, [[text]]}` or
  `{:error, message}`.
  """
  def rows(binary) when is_binary(binary) do
    with {:ok, parts} <- unzip(binary),
         {:ok, sheet} <- first_sheet(parts),
         {:ok, strings} <- shared_strings(parts),
         {:ok, dates} <- date_styles(parts) do
      sheet_rows(Map.fetch!(parts, sheet), strings, dates)
    end
  end

  def rows(_binary), do: {:error, "the file is not an XLSX workbook"}

  # Zip ---------------------------------------------------------------------------

  defp unzip(binary) do
    with {:ok, [_comment | entries]} <- :zip.list_dir(binary),
         size = Enum.sum(for {:zip_file, _, info, _, _, _} <- entries, do: elem(info, 1)),
         true <- size <= @max_size || {:error, :too_large},
         {:ok, files} <- :zip.unzip(binary, [:memory]) do
      {:ok, Map.new(files, fn {name, data} -> {List.to_string(name), data} end)}
    else
      {:error, :too_large} -> {:error, "the workbook is too large"}
      _ -> {:error, "the file is not an XLSX workbook"}
    end
  end

  # The path of the first sheet: the workbook's first `sheet`, by its
  # relationship; else `sheet1.xml`.
  defp first_sheet(parts) do
    path =
      with xml when is_binary(xml) <- parts["xl/workbook.xml"],
           rels when is_binary(rels) <- parts["xl/_rels/workbook.xml.rels"],
           {:ok, [id | _]} <- collect(xml, "sheet", &attr(&1, "id")),
           {:ok, targets} <- collect(rels, "Relationship", &{attr(&1, "Id"), attr(&1, "Target")}),
           {_, target} when is_binary(target) <- List.keyfind(targets, id, 0) do
        sheet_path(target)
      else
        _ -> "xl/worksheets/sheet1.xml"
      end

    if Map.has_key?(parts, path),
      do: {:ok, path},
      else: {:error, "the workbook has no sheet"}
  end

  defp sheet_path("/" <> target), do: target
  defp sheet_path("xl/" <> _ = target), do: target
  defp sheet_path(target), do: "xl/" <> target

  # Shared strings ----------------------------------------------------------------

  # The texts of `sharedStrings.xml` in order: an `si`'s text is its `t`s
  # (a rich text has several runs), without the phonetic runs (`rPh`).
  defp shared_strings(parts) do
    case parts["xl/sharedStrings.xml"] do
      nil ->
        {:ok, {}}

      xml ->
        sax(xml, {[], nil, false}, fn
          {:startElement, _, "si", _, _}, {acc, _, _} -> {acc, [], false}
          {:startElement, _, "rPh", _, _}, {acc, text, _} -> {acc, text, :skip}
          {:endElement, _, "rPh", _}, {acc, text, _} -> {acc, text, false}
          {:startElement, _, "t", _, _}, {acc, text, false} -> {acc, text, true}
          {:endElement, _, "t", _}, {acc, text, true} -> {acc, text, false}
          {:characters, chars}, {acc, text, true} -> {acc, [text | chars], true}
          {:endElement, _, "si", _}, {acc, text, _} -> {[text(text) | acc], nil, false}
          _event, state -> state
        end)
        |> case do
          {:ok, {acc, _, _}} -> {:ok, acc |> Enum.reverse() |> List.to_tuple()}
          error -> error
        end
    end
  end

  # Styles ------------------------------------------------------------------------

  # The indexes of the cell styles (`cellXfs`) whose number format is a date.
  defp date_styles(parts) do
    case parts["xl/styles.xml"] do
      nil ->
        {:ok, MapSet.new()}

      xml ->
        sax(xml, {%{}, [], false}, fn
          {:startElement, _, "numFmt", _, attrs}, {custom, xfs, in?} ->
            {Map.put(custom, attr(attrs, "numFmtId"), attr(attrs, "formatCode")), xfs, in?}

          {:startElement, _, "cellXfs", _, _}, {custom, xfs, _} ->
            {custom, xfs, true}

          {:endElement, _, "cellXfs", _}, {custom, xfs, _} ->
            {custom, xfs, false}

          {:startElement, _, "xf", _, attrs}, {custom, xfs, true} ->
            {custom, [attr(attrs, "numFmtId") | xfs], true}

          _event, state ->
            state
        end)
        |> dates()
    end
  end

  defp dates({:ok, {custom, xfs, _}}) do
    dates =
      xfs
      |> Enum.reverse()
      |> Enum.with_index()
      |> Enum.filter(fn {id, _} -> date_format?(id, custom) end)
      |> MapSet.new(&elem(&1, 1))

    {:ok, dates}
  end

  defp dates(error), do: error

  defp date_format?(nil, _custom), do: false

  defp date_format?(id, custom) do
    case Map.fetch(custom, id) do
      {:ok, code} when is_binary(code) -> date_code?(code)
      _ -> String.to_integer(id) in @date_formats
    end
  rescue
    ArgumentError -> false
  end

  # A format code with a day or a year outside quotes and brackets (`[Red]`,
  # `[$-409]`): `yyyy-mm-dd`, `d/m/yy h:mm`. A time alone stays a number.
  defp date_code?(code) do
    code
    |> String.replace(~r/"[^"]*"|\[[^\]]*\]|\\./, "")
    |> String.downcase()
    |> String.match?(~r/[dy]/)
  end

  # The sheet -----------------------------------------------------------------------

  defp sheet_rows(xml, strings, dates) do
    initial = %{rows: [], row: nil, cell: nil, text: nil}

    sax(xml, initial, fn
      {:startElement, _, "row", _, attrs}, s ->
        %{s | row: {row_index(attrs, length(s.rows)), []}}

      {:endElement, _, "row", _}, %{row: {index, cells}} = s ->
        %{s | rows: [{index, Enum.reverse(cells)} | s.rows], row: nil}

      {:startElement, _, "c", _, attrs}, s ->
        %{
          s
          | cell: %{
              ref: attr(attrs, "r"),
              type: attr(attrs, "t"),
              style: attr(attrs, "s"),
              value: nil
            }
        }

      {:startElement, _, name, _, _}, %{cell: %{}} = s when name in ["v", "t"] ->
        %{s | text: []}

      {:characters, chars}, %{text: text} = s when is_list(text) ->
        %{s | text: [text | chars]}

      {:endElement, _, name, _}, %{cell: %{} = cell, text: text} = s
      when name in ["v", "t"] and is_list(text) ->
        %{s | cell: %{cell | value: (cell.value || "") <> text(text)}, text: nil}

      {:endElement, _, "c", _}, %{cell: %{} = cell, row: {index, cells}} = s ->
        value = cell_text(cell, strings, dates)
        %{s | row: {index, [{column(cell.ref, length(cells)), value} | cells]}, cell: nil}

      _event, s ->
        s
    end)
    |> case do
      {:ok, %{rows: rows}} -> {:ok, layout(Enum.reverse(rows))}
      error -> error
    end
  end

  # The rows in order, each cell at its column; empty rows dropped.
  defp layout(rows) do
    rows
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {_index, cells} ->
      width = cells |> Enum.map(&elem(&1, 0)) |> Enum.max(fn -> -1 end)
      by_column = Map.new(cells)

      0..width//1
      |> Enum.map(&Map.get(by_column, &1, ""))
      |> trim_trailing()
    end)
    |> Enum.reject(&(&1 == []))
  end

  defp trim_trailing(cells) do
    cells |> Enum.reverse() |> Enum.drop_while(&(&1 == "")) |> Enum.reverse()
  end

  defp row_index(attrs, fallback) do
    case Integer.parse(attr(attrs, "r") || "") do
      {n, ""} -> n
      _ -> fallback + 1
    end
  end

  # The column of a cell reference (`C7` is 2), else the next column.
  defp column(ref, fallback) when is_binary(ref) do
    case Regex.run(~r/^([A-Z]+)/, ref) do
      [_, letters] ->
        letters
        |> String.to_charlist()
        |> Enum.reduce(0, fn c, acc -> acc * 26 + (c - ?A + 1) end)
        |> Kernel.-(1)

      _ ->
        fallback
    end
  end

  defp column(_ref, fallback), do: fallback

  defp cell_text(%{value: nil}, _strings, _dates), do: ""
  defp cell_text(%{type: "s", value: v}, strings, _dates), do: shared(strings, v)
  defp cell_text(%{type: "b", value: "1"}, _strings, _dates), do: "true"
  defp cell_text(%{type: "b", value: _}, _strings, _dates), do: "false"
  defp cell_text(%{type: "e"}, _strings, _dates), do: ""
  defp cell_text(%{type: t, value: v}, _strings, _dates) when t in ["str", "inlineStr"], do: v

  defp cell_text(%{value: v, style: style}, _strings, dates) do
    case Float.parse(v) do
      {number, ""} ->
        if style && date_style?(style, dates), do: date(number), else: number_text(v, number)

      _ ->
        v
    end
  end

  defp cell_text(_cell, _strings, _dates), do: ""

  defp date_style?(style, dates) do
    case Integer.parse(style) do
      {n, ""} -> MapSet.member?(dates, n)
      _ -> false
    end
  end

  defp shared(strings, v) do
    case Integer.parse(v) do
      {i, ""} when i >= 0 and i < tuple_size(strings) -> elem(strings, i)
      _ -> ""
    end
  end

  # `12.0` is `12`; other numbers keep the shortest form that reads back.
  defp number_text(raw, number) do
    cond do
      number == Float.round(number) and abs(number) < 1.0e15 -> Integer.to_string(trunc(number))
      String.contains?(raw, ["E", "e"]) -> Float.to_string(number)
      true -> raw
    end
  end

  # A date serial (days since 1899-12-30, the 1900 date system; the fraction
  # is the time of day) as an ISO date, or a date and time.
  defp date(serial) do
    days = trunc(Float.floor(serial))
    seconds = round((serial - days) * 86_400)
    date = Date.add(~D[1899-12-30], days)

    if seconds == 0 do
      Date.to_iso8601(date)
    else
      date
      |> NaiveDateTime.new!(Time.from_seconds_after_midnight(min(seconds, 86_399)))
      |> NaiveDateTime.to_iso8601()
    end
  end

  # XML -------------------------------------------------------------------------------

  defp collect(xml, element, fun) do
    sax(xml, [], fn
      {:startElement, _, ^element, _, attrs}, acc -> [fun.(attrs) | acc]
      _event, acc -> acc
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  # Runs `fun` on each SAX event of `xml` (`characters` as a charlist; local
  # names as strings).
  defp sax(xml, state, fun) do
    event_fun = fn event, _location, acc -> fun.(normalize(event), acc) end

    case :xmerl_sax_parser.stream(xml, [
           :disallow_entities,
           {:event_fun, event_fun},
           {:event_state, state}
         ]) do
      {:ok, state, _rest} -> {:ok, state}
      _ -> {:error, "the workbook could not be read"}
    end
  catch
    _kind, _reason -> {:error, "the workbook could not be read"}
  end

  defp normalize({:startElement, uri, local, qname, attrs}),
    do: {:startElement, uri, List.to_string(local), qname, attrs}

  defp normalize({:endElement, uri, local, qname}),
    do: {:endElement, uri, List.to_string(local), qname}

  defp normalize({:characters, chars}), do: {:characters, chars}
  defp normalize(event), do: event

  defp attr(attrs, name) do
    Enum.find_value(attrs, fn {_uri, _prefix, local, value} ->
      if List.to_string(local) == name, do: List.to_string(value)
    end)
  end

  defp text(iodata), do: iodata |> :unicode.characters_to_binary() |> to_string()
end
