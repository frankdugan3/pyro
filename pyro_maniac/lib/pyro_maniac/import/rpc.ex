defmodule PyroManiac.Import.Rpc do
  @moduledoc """
  The generic action `pyro_maniac_import_<action>` of a create action
  exposed with `import? true` (`PyroManiac.Resource.Expose`): checks
  (`mode: "preview"`) or creates (`mode: "run"`) the `rows`
  (`PyroManiac.Import`), with the scope of the call. With `upsert: true`
  (the user checked "Update existing records") and `import_upsert` on the
  `expose`, a row that matches a record by the identity updates it;
  `upsert: true` without `import_upsert` is refused. It gives `%{total:,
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
    with {:ok, upsert} <- upsert(input.resource, action, args[:upsert] == true) do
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

  # An import updates existing records only when the user asks for it
  # (`upsert: true`) and the `expose` allows it (`import_upsert`).
  defp upsert(_resource, _action, false), do: {:ok, nil}

  defp upsert(resource, action, true) do
    case PyroManiac.Resource.Info.exposed(resource, action) do
      %{import_upsert: identity} when identity != nil ->
        {:ok, identity}

      _ ->
        {:error,
         Ash.Error.Changes.InvalidArgument.exception(
           field: :upsert,
           message: "this import only creates records"
         )}
    end
  end
end
