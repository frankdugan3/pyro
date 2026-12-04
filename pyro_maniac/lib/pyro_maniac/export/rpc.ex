defmodule PyroManiac.Export.Rpc do
  @moduledoc """
  The generic action `pyro_maniac_export_<read>` of an exposed read action
  (`PyroManiac.Resource.Expose`): every matching record as a file
  (`PyroManiac.Export`).

  The arguments: `input` (optional, the read action's arguments), `filter`
  (optional, a filter input with the client's names), `sort` (optional,
  the client's sort input, `"-brewDate"`), `format` (`csv` or `xlsx`) and
  `columns` (`[%{field:, label:}]`, the server's field names). It gives
  `%{filename:, content_type:, data:, queued: false}`, the file in Base64,
  and runs with the scope of the call.

  With `ids` (a selection of a few rows), only those records, at once.
  Without them, when the resource names an export file resource
  (`export_files`, `PyroManiac.Exports`), it requests a file that a job
  writes and gives `%{queued: true, id:}`: the owner hears when it is
  ready.
  """
  @moduledoc group: "PyroManiac"

  use Ash.Resource.Actions.Implementation

  alias PyroManiac.Aggregate.Rpc, as: AggregateRpc

  @impl true
  def run(input, opts, context) do
    action = Keyword.fetch!(opts, :action)
    args = input.arguments
    resource = input.resource

    filter = filter(args[:filter], resource)

    columns =
      Enum.map(args[:columns] || [], fn c ->
        %{field: AggregateRpc.underscore(c[:field]), label: c[:label]}
      end)

    export_opts = [
      actor: context.actor,
      tenant: context.tenant,
      context: context.source_context || %{},
      input: AggregateRpc.server_input(args[:input]),
      filter: filter,
      sort: args[:sort]
    ]

    case {args[:ids] || [], PyroManiac.Resource.Info.export_files(resource)} do
      {[], nil} -> download(resource, action, columns, args[:format], export_opts)
      {[], exports} -> request(exports, resource, action, columns, args, export_opts)
      {ids, _} -> download(resource, action, columns, args[:format], [{:ids, ids} | export_opts])
    end
  end

  defp filter(map, resource) when is_map(map) and map_size(map) > 0,
    do: PyroManiac.Bulk.Rpc.server_names(map, resource)

  defp filter(_filter, _resource), do: nil

  # A full export: a file that a job writes (`PyroManiac.Exports`).
  defp request(exports, resource, action, columns, args, opts) do
    input = %{
      resource: inspect(resource),
      read_action: Atom.to_string(action),
      format: args[:format],
      columns: Enum.map(columns, &%{"field" => to_string(&1.field), "label" => &1.label}),
      input: opts[:input],
      filter: opts[:filter],
      sort: args[:sort]
    }

    exports
    |> Ash.Changeset.for_create(:request, input, Keyword.take(opts, [:actor, :tenant, :context]))
    |> Ash.create()
    |> case do
      {:ok, export} ->
        {:ok, %{queued: true, id: export.id, filename: nil, content_type: nil, data: nil}}

      {:error, error} ->
        {:error, error}
    end
  end

  defp download(resource, action, columns, format, opts) do
    case PyroManiac.Export.run(resource, action, columns, format, opts) do
      {:ok, file} ->
        {:ok, Map.merge(file, %{data: Base.encode64(file.data), queued: false, id: nil})}

      {:error, message} when is_binary(message) ->
        {:error, Ash.Error.Changes.InvalidArgument.exception(field: :columns, message: message)}

      {:error, error} ->
        {:error, error}
    end
  end
end
