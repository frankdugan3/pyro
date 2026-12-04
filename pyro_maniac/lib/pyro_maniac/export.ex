defmodule PyroManiac.Export do
  @moduledoc """
  Every record of a read as a file: CSV (UTF-8 with a byte order mark, so
  spreadsheets read its accents) or XLSX (one sheet, numbers as numbers).
  The records are read with the read action (its filter, preparations and
  policies), the list's filter and sort, in batches
  (`Ash.stream!/2`).

  A column is `%{field:, label:}`: an attribute, a calculation or an
  aggregate that `expose` loads (its value), or a relationship that it
  loads (the related record's label, `default_label`). The header row has
  the labels.
  """
  @moduledoc group: "PyroManiac"

  @formats %{
    "csv" => {"text/csv", "csv"},
    "xlsx" => {"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "xlsx"}
  }

  @doc "The formats: `csv` and `xlsx`."
  def formats, do: Map.keys(@formats)

  @doc """
  Exports the records of the read `action`. Options: `:actor`, `:tenant`,
  `:context`, `:input` (the action's arguments), `:filter` (a filter input
  with the server's names), `:sort` (Ash's sort input, `"-brew_date"`),
  `:ids` (only these records: a selection) and `:name` (the file name
  without its extension). Gives `{:ok, %{filename:,
  content_type:, data:}}` or `{:error, message}`.
  """
  def run(resource, action, columns, format, opts \\ []) do
    with {:ok, {content_type, ext}} <- format(format),
         {:ok, columns} <- columns(resource, action, columns),
         {:ok, query} <- PyroManiac.Aggregate.query(resource, action, opts) do
      query =
        query
        |> sort(resource, action, opts[:sort])
        |> only(resource, opts[:ids])
        |> Ash.Query.load(loads(columns))

      rows =
        query
        |> Ash.stream!(
          Keyword.take(opts, [:actor, :tenant, :context]) ++
            [batch_size: 500, allow_stream_with: :full_read]
        )
        |> Enum.map(fn record -> Enum.map(columns, &value(record, &1)) end)

      header = Enum.map(columns, & &1.label)
      name = opts[:name] || Ash.Resource.Info.plural_name(resource) || "export"

      data =
        case ext do
          "csv" -> csv([header | rows])
          "xlsx" -> xlsx([header | rows])
        end

      {:ok, %{filename: "#{name}.#{ext}", content_type: content_type, data: data}}
    end
  rescue
    error in [Ash.Error.Forbidden, Ash.Error.Invalid] -> {:error, error}
  end

  defp format(format) do
    case Map.fetch(@formats, to_string(format)) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, "the format is #{Enum.join(formats(), " or ")}"}
    end
  end

  defp columns(resource, action, columns) do
    loads =
      case PyroManiac.Resource.Info.exposed(resource, action) do
        %{loads: loads} -> loads
        nil -> []
      end

    Enum.reduce_while(columns, {:ok, []}, fn column, {:ok, acc} ->
      name = to_string(column[:field])

      case column_kind(resource, loads, name) do
        nil ->
          {:halt, {:error, "`#{name}` is not a field that `expose #{inspect(action)}` loads"}}

        kind ->
          {:cont, {:ok, acc ++ [Map.merge(kind, %{label: to_string(column[:label] || name)})]}}
      end
    end)
  end

  defp column_kind(resource, loads, name) do
    Enum.find_value(loads, fn
      field when is_atom(field) ->
        if Atom.to_string(field) == name and Ash.Resource.Info.field(resource, field),
          do: %{field: field, relationship: nil}

      {rel, _fields} when is_atom(rel) ->
        if Atom.to_string(rel) == name, do: relationship_column(resource, rel)

      _ ->
        nil
    end)
  end

  defp relationship_column(resource, rel) do
    case Ash.Resource.Info.relationship(resource, rel) do
      %{cardinality: :one, destination: destination} ->
        %{field: rel, relationship: PyroManiac.Resource.Info.default_label(destination)}

      _ ->
        nil
    end
  end

  defp loads(columns) do
    Enum.flat_map(columns, fn
      %{field: field, relationship: nil} ->
        [field]

      %{field: rel, relationship: label} ->
        [{rel, if(label, do: [label], else: [])}]
    end)
  end

  defp only(query, _resource, ids) when ids in [nil, []], do: query

  defp only(query, resource, ids) do
    [key] = Ash.Resource.Info.primary_key(resource)
    Ash.Query.do_filter(query, [{key, [in: ids]}])
  end

  defp sort(query, _resource, _action, nil), do: query
  defp sort(query, _resource, _action, ""), do: query

  defp sort(query, resource, action, sort) do
    server =
      sort
      |> String.split(",", trim: true)
      |> Enum.map_join(",", fn part ->
        {prefix, name} = split_prefix(String.trim(part))
        prefix <> Macro.underscore(name)
      end)

    case PyroManiac.Surface.restrict_sort_input(resource, action, server) do
      nil -> query
      "" -> query
      input -> Ash.Query.sort_input(query, input)
    end
  end

  defp split_prefix("++" <> rest), do: {"++", rest}
  defp split_prefix("--" <> rest), do: {"--", rest}
  defp split_prefix("+" <> rest), do: {"+", rest}
  defp split_prefix("-" <> rest), do: {"-", rest}
  defp split_prefix(rest), do: {"", rest}

  defp value(record, %{field: field, relationship: nil}),
    do: PyroManiac.Localize.plain(Map.get(record, field))

  defp value(record, %{field: rel, relationship: label}) do
    case Map.get(record, rel) do
      %{} = related when not is_struct(related, Ash.NotLoaded) ->
        if label, do: Map.get(related, label), else: Map.get(related, :id)

      _ ->
        nil
    end
  end

  # CSV ---------------------------------------------------------------------------

  @doc """
  Rows as CSV (RFC 4180, CRLF), with a UTF-8 byte order mark.

      iex> PyroManiac.Export.csv([["Name", "Note"], ["IPA", "hoppy, \\"fresh\\""]])
      "\\uFEFFName,Note\\r\\nIPA,\\"hoppy, \\"\\"fresh\\"\\"\\"\\r\\n"
  """
  def csv(rows) do
    "﻿" <>
      Enum.map_join(rows, fn row -> Enum.map_join(row, ",", &csv_cell/1) <> "\r\n" end)
  end

  defp csv_cell(value) do
    text = text(value)

    if String.contains?(text, [",", "\"", "\n", "\r"]),
      do: "\"" <> String.replace(text, "\"", "\"\"") <> "\"",
      else: text
  end

  @doc false
  def text(nil), do: ""
  def text(true), do: "true"
  def text(false), do: "false"
  def text(%Decimal{} = d), do: Decimal.to_string(d, :normal)
  def text(%Date{} = d), do: Date.to_iso8601(d)
  def text(%DateTime{} = d), do: DateTime.to_iso8601(d)
  def text(%NaiveDateTime{} = d), do: NaiveDateTime.to_iso8601(d)
  def text(%Time{} = t), do: Time.to_iso8601(t)
  def text(value) when is_atom(value), do: Atom.to_string(value)
  def text(value) when is_binary(value), do: value
  def text(value) when is_number(value), do: to_string(value)
  def text(value) when is_list(value), do: Enum.map_join(value, ", ", &text/1)
  def text(value), do: inspect(value)

  # XLSX --------------------------------------------------------------------------

  @doc """
  Rows as an XLSX workbook of one sheet: numbers (integers, floats,
  decimals) as numbers, everything else as text.
  """
  def xlsx(rows) do
    files = [
      {~c"[Content_Types].xml", content_types()},
      {~c"_rels/.rels", rels()},
      {~c"xl/workbook.xml", workbook()},
      {~c"xl/_rels/workbook.xml.rels", workbook_rels()},
      {~c"xl/worksheets/sheet1.xml", sheet(rows)}
    ]

    {:ok, {_name, zip}} = :zip.create(~c"export.xlsx", files, [:memory])
    zip
  end

  defp sheet(rows) do
    body =
      rows
      |> Enum.with_index(1)
      |> Enum.map_join(fn {row, r} ->
        cells =
          row
          |> Enum.with_index()
          |> Enum.map_join(fn {value, c} ->
            cell(column_name(c) <> Integer.to_string(r), value)
          end)

        ~s(<row r="#{r}">#{cells}</row>)
      end)

    ~s(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) <>
      ~s(<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">) <>
      "<sheetData>#{body}</sheetData></worksheet>"
  end

  defp cell(_ref, nil), do: ""

  defp cell(ref, value) when is_integer(value) or is_float(value),
    do: ~s(<c r="#{ref}"><v>#{value}</v></c>)

  defp cell(ref, %Decimal{} = d),
    do: ~s(<c r="#{ref}"><v>#{Decimal.to_string(d, :normal)}</v></c>)

  defp cell(ref, value),
    do:
      ~s(<c r="#{ref}" t="inlineStr"><is><t xml:space="preserve">#{escape(text(value))}</t></is></c>)

  @doc false
  # 0 is A, 25 Z, 26 AA.
  def column_name(i) when i < 26, do: <<?A + i>>
  def column_name(i), do: column_name(div(i, 26) - 1) <> column_name(rem(i, 26))

  defp escape(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace(~r/[\x00-\x08\x0B\x0C\x0E-\x1F]/, "")
  end

  defp content_types do
    ~s(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) <>
      ~s(<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">) <>
      ~s(<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>) <>
      ~s(<Default Extension="xml" ContentType="application/xml"/>) <>
      ~s(<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>) <>
      ~s(<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>) <>
      "</Types>"
  end

  defp rels do
    ~s(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) <>
      ~s(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">) <>
      ~s(<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>) <>
      "</Relationships>"
  end

  defp workbook do
    ~s(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) <>
      ~s(<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">) <>
      ~s(<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>)
  end

  defp workbook_rels do
    ~s(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) <>
      ~s(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">) <>
      ~s(<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>) <>
      "</Relationships>"
  end
end
