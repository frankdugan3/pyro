defmodule PyroManiac.Import do
  @moduledoc """
  Records from a file, with a create action exposed with `import? true`
  (`PyroManiac.Resource.Expose`). The browser reads a CSV, and the server
  reads an XLSX (its first sheet, `cells/1`); the browser sends the rows,
  each a map of the action's inputs by name; a value that is empty is left
  out, and a name that is not a public input of the action is ignored.

  - `:preview` checks each row against the action (its validations and
    changes, with the actor) and creates nothing;
  - `:pm-run` creates the rows that pass, in one `Ash.bulk_create/4`, and
    reports the others. Each row succeeds or fails on its own: when the
    data layer refuses a batch (a unique index), its rows are created one
    by one. With `upsert: identity` (`import_upsert` of
    `expose`), a row whose identity matches a record updates that record
    with the fields of its columns (an upsert; one `Ash.bulk_create/4` for
    each set of columns that the rows fill).

  Both give `{:ok, %{total:, ok:, errors: [%{row:, message:}]}}`, `row`
  counting from 1 (the first row after the header). `ok` of a preview is
  the number of rows that would be created.
  """
  @moduledoc group: "PyroManiac"

  alias PyroManiac.Bulk.Rpc, as: BulkRpc

  @doc """
  The cells of a file's first sheet, as text (`PyroManiac.Import.Xlsx`):
  the file in Base64 (an XLSX workbook). `{:ok, [[text]]}` or `{:error,
  message}`.
  """
  def cells(base64) when is_binary(base64) do
    case Base.decode64(base64, ignore: :whitespace) do
      {:ok, binary} -> PyroManiac.Import.Xlsx.rows(binary)
      :error -> {:error, "the file is not an XLSX workbook"}
    end
  end

  def cells(_file), do: {:error, "the file is not an XLSX workbook"}

  @doc "The public inputs of a create action: its accepted attributes and public arguments."
  def inputs(resource, action) do
    case Ash.Resource.Info.action(resource, action) do
      %{type: :create} = a ->
        (a.accept || []) ++ for(arg <- a.arguments, Map.get(arg, :public?, true), do: arg.name)

      _ ->
        []
    end
  end

  @doc """
  Imports `rows` with the create `action` of `resource` (`mode` `:preview`
  or `:pm-run`). Options: `:actor`, `:tenant`, `:context`, and `:upsert` (an
  identity of the resource: rows that match a record update it).
  """
  def run(resource, action, rows, mode, opts \\ []) do
    names = Map.new(inputs(resource, action), &{Atom.to_string(&1), &1})
    scope = Keyword.take(opts, [:actor, :tenant, :context])

    if names == %{} do
      {:error, "#{inspect(action)} is not a create action of #{inspect(resource)} with inputs"}
    else
      inputs = Enum.map(rows, &row_input(&1, names))

      checked =
        inputs
        |> Enum.with_index(1)
        |> Enum.map(fn {input, row} -> check_row(resource, action, input, row, scope) end)

      errors = for {:error, row, message} <- checked, do: %{row: row, message: message}
      valid = for {:ok, row, input} <- checked, do: {row, input}

      case mode(mode) do
        :preview -> {:ok, %{total: length(rows), ok: length(valid), errors: errors}}
        :run -> create(resource, action, rows, valid, errors, scope, opts[:upsert])
        nil -> {:error, "the mode is preview or run"}
      end
    end
  end

  defp check_row(resource, action, input, row, scope) do
    changeset = Ash.Changeset.for_create(resource, action, input, scope)

    if changeset.valid?,
      do: {:ok, row, input},
      else: {:error, row, message(changeset.errors)}
  end

  defp mode(mode) when mode in [:preview, "preview"], do: :preview
  defp mode(mode) when mode in [:run, "run"], do: :run
  defp mode(_mode), do: nil

  defp create(_resource, _action, rows, [], errors, _scope, _upsert),
    do: {:ok, %{total: length(rows), ok: 0, errors: errors}}

  defp create(resource, action, rows, valid, errors, scope, nil) do
    {ok, failed} = bulk(resource, action, valid, scope)
    {:ok, %{total: length(rows), ok: ok, errors: Enum.sort_by(errors ++ failed, & &1.row)}}
  end

  # An upsert writes the fields of the row's columns: the rows that fill
  # the same columns go in one bulk create.
  defp create(resource, action, rows, valid, errors, scope, identity) do
    {ok, failed} =
      valid
      |> Enum.group_by(fn {_row, input} -> input |> Map.keys() |> Enum.sort() end)
      |> Enum.reduce({0, []}, fn {keys, group}, {ok, failed} ->
        fields = Enum.filter(keys, &Ash.Resource.Info.attribute(resource, &1))

        upsert = [
          upsert?: true,
          upsert_identity: identity,
          upsert_fields: {:replace, fields}
        ]

        {group_ok, group_failed} = bulk(resource, action, group, scope ++ upsert)
        {ok + group_ok, failed ++ group_failed}
      end)

    {:ok, %{total: length(rows), ok: ok, errors: Enum.sort_by(errors ++ failed, & &1.row)}}
  end

  # A row that fails in the data layer (a unique index) fails the whole
  # INSERT of its batch (each batch is a transaction), and its error does
  # not name the row. So the rows that are not created are created again
  # one by one: each succeeds or fails alone, and its errors are its own.
  # Without a failure, the rows go in one bulk create.
  defp bulk(resource, action, [{row, _input}] = valid, opts) do
    result = bulk_create(resource, action, valid, opts)

    failed =
      for error <- List.wrap(result.errors),
          do: %{row: row, message: BulkRpc.error_message(error)}

    {length(List.wrap(result.records)), failed}
  end

  defp bulk(resource, action, valid, opts) do
    result = bulk_create(resource, action, valid, opts)
    created = MapSet.new(List.wrap(result.records), & &1.__metadata__.bulk_create_index)

    valid
    |> Enum.with_index()
    |> Enum.reject(fn {_row, index} -> MapSet.member?(created, index) end)
    |> Enum.reduce({MapSet.size(created), []}, fn {one, _index}, {ok, failed} ->
      {one_ok, one_failed} = bulk(resource, action, [one], opts)
      {ok + one_ok, failed ++ one_failed}
    end)
  end

  defp bulk_create(resource, action, valid, opts) do
    Ash.bulk_create(
      Enum.map(valid, &elem(&1, 1)),
      resource,
      action,
      opts ++
        [
          return_errors?: true,
          stop_on_error?: false,
          return_records?: true,
          notify?: true,
          sorted?: true
        ]
    )
  end

  defp row_input(row, names) when is_map(row) do
    for {key, value} <- row,
        name = Map.get(names, Macro.underscore(to_string(key))) || Map.get(names, to_string(key)),
        name != nil,
        not blank?(value),
        into: %{},
        do: {name, value}
  end

  defp row_input(_row, _names), do: %{}

  defp blank?(nil), do: true
  defp blank?(value) when is_binary(value), do: String.trim(value) == ""
  defp blank?(_value), do: false

  defp message(errors) do
    errors
    |> List.wrap()
    |> Enum.map(fn error ->
      field = Map.get(error, :field) || List.first(Map.get(error, :fields) || [])
      text = BulkRpc.error_message(error)
      if field, do: "#{field}: #{text}", else: text
    end)
    |> Enum.uniq()
    |> Enum.join(" ")
  end
end
