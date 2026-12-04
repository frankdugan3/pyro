if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Exports.Generate do
    @moduledoc """
    The change of `generate` of `PyroManiac.Exports`: writes the file of the
    export with `PyroManiac.Export`, with the actor of the action (the owner:
    the read's policies apply), attaches it to the row (AshStorage's
    `attach_file`, with the actor) and marks it `:ready`; an export that
    fails is `:failed` with its error. Then the owner gets a notification
    (`notifications` of the `exports` section): `"export_ready"` or
    `"export_failed"`, with the file's `label` and download `url`.
    """
    use Ash.Resource.Change

    alias PyroManiac.Exports.Request

    require Logger

    @impl true
    def change(changeset, _opts, context) do
      changeset
      |> Ash.Changeset.before_action(&write(&1, context))
      |> Ash.Changeset.after_action(fn changeset, record ->
        with {:ok, record} <- attach(record, changeset.context[:pyro_maniac_export], context) do
          notify(record, context)
          {:ok, record}
        end
      end)
    end

    defp attach(record, nil, _context), do: {:ok, record}

    defp attach(record, file, context) do
      case AshStorage.Operations.attach(
             record,
             :file,
             file.data,
             Keyword.merge(Ash.Context.to_opts(context),
               filename: file.filename,
               content_type: file.content_type
             )
           ) do
        {:ok, %{record: attached}} -> {:ok, attached}
        {:error, error} -> {:error, error}
      end
    end

    defp write(changeset, context) do
      export = changeset.data

      case run(export, context) do
        {:ok, file} ->
          changeset
          |> Ash.Changeset.force_change_attributes(%{
            state: :ready,
            error: nil,
            filename: file.filename,
            content_type: file.content_type,
            size: byte_size(file.data)
          })
          |> Ash.Changeset.put_context(:pyro_maniac_export, file)

        {:error, message} ->
          Ash.Changeset.force_change_attributes(changeset, %{state: :failed, error: message})
      end
    end

    defp run(export, context) do
      with resource when not is_nil(resource) <- Request.exported(export.resource),
           action when not is_nil(action) <- Request.exposed_read(resource, export.read_action) do
        opts = [
          actor: context.actor,
          tenant: context.tenant,
          input: export.input,
          filter: export.filter,
          sort: export.sort,
          name: export.name
        ]

        case PyroManiac.Export.run(resource, action, columns(export.columns), export.format, opts) do
          {:ok, file} -> {:ok, file}
          {:error, message} when is_binary(message) -> {:error, message}
          {:error, error} -> {:error, Exception.message(error)}
        end
      else
        _ -> {:error, "the export names no exposed read action"}
      end
    rescue
      error ->
        Logger.error("PyroManiac.Exports: " <> Exception.format(:error, error, __STACKTRACE__))
        {:error, "the export failed"}
    end

    defp columns(columns) do
      for column <- columns || [] do
        %{field: column["field"] || column[:field], label: column["label"] || column[:label]}
      end
    end

    defp notify(%{state: state} = record, context) when state in [:ready, :failed] do
      with notifications when not is_nil(notifications) <-
             PyroManiac.Exports.option(record.__struct__, :notifications) do
        kind = if state == :ready, do: "export_ready", else: "export_failed"
        label = record.filename || record.name || "export"
        url = if state == :ready, do: PyroManiac.Exports.url(record.__struct__, record)

        notifications
        |> Ash.Changeset.for_create(
          :notify,
          %{recipient_id: record.owner_id, kind: kind, values: %{label: label, url: url}},
          actor: context.actor,
          tenant: context.tenant
        )
        |> Ash.create()
      end

      :ok
    end

    defp notify(_record, _context), do: :ok
  end
end
