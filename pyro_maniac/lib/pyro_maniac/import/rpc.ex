defmodule PyroManiac.Import.Rpc do
  @moduledoc """
  The generic action `pyro_maniac_import_<action>` of a create action
  exposed with `import? true` (`PyroManiac.Resource.Expose`): checks
  (`mode: "preview"`) or creates (`mode: "run"`) the `rows`
  (`PyroManiac.Import`), with the scope of the call; with `import_upsert`,
  a row that matches a record by the identity updates it. It gives `%{total:,
  ok:, errors: [%{row:, message:}]}`. `mode: "read"` reads the `file` (an
  XLSX in Base64, its first sheet) and gives its `cells` (the rows of
  text, the header first), which the browser maps as a CSV's.
  """
  @moduledoc group: "PyroManiac"

  use Ash.Resource.Actions.Implementation

  @impl true
  def run(input, opts, context) do
    action = Keyword.fetch!(opts, :action)
    args = input.arguments

    scope = [actor: context.actor, tenant: context.tenant, context: context.source_context || %{}]

    if args[:mode] == "read", do: read(args[:file]), else: import_rows(input, action, args, scope)
  end

  defp read(file) do
    case PyroManiac.Import.cells(file) do
      {:ok, cells} ->
        {:ok, %{total: max(length(cells) - 1, 0), ok: 0, errors: [], cells: cells}}

      {:error, message} ->
        {:error, Ash.Error.Changes.InvalidArgument.exception(field: :file, message: message)}
    end
  end

  defp import_rows(input, action, args, scope) do
    upsert =
      case PyroManiac.Resource.Info.exposed(input.resource, action) do
        %{import_upsert: identity} -> identity
        _ -> nil
      end

    case PyroManiac.Import.run(
           input.resource,
           action,
           args[:rows] || [],
           args[:mode],
           scope ++ [upsert: upsert]
         ) do
      {:ok, result} ->
        {:ok, result}

      {:error, message} ->
        {:error, Ash.Error.Changes.InvalidArgument.exception(field: :mode, message: message)}
    end
  end
end
