if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Storage.AttachBlobs do
    @moduledoc """
    An action change that attaches files uploaded before the record existed
    (`PyroManiac.Storage.upload/3`) to a `has_many_attached` of the record:
    the ids of their blobs come in an argument, and each becomes an
    attachment after the action.

        create :create do
          argument :files_blob_ids, {:array, :uuid}, default: []

          change {PyroManiac.Storage.AttachBlobs,
                  argument: :files_blob_ids, attachment: :files}
        end

    A blob is attached only by the actor who uploaded it, and only while no
    record has it, so an id that the client sends cannot take another
    user's file. The blob, the check and the attachment run with the
    action's actor and tenant. `PyroManiac.Comments` adds this to the
    comment resource's `create`.
    """
    @moduledoc group: "PyroManiac"

    use Ash.Resource.Change

    alias PyroManiac.Storage.Upload

    @impl true
    def init(opts) do
      cond do
        not is_atom(opts[:argument]) or opts[:argument] == nil ->
          {:error, "argument is required"}

        not is_atom(opts[:attachment]) or opts[:attachment] == nil ->
          {:error, "attachment is required"}

        true ->
          {:ok, opts}
      end
    end

    @impl true
    def change(changeset, opts, context) do
      argument = opts[:argument]

      Ash.Changeset.after_action(changeset, fn changeset, record ->
        ids =
          changeset
          |> Ash.Changeset.get_argument(argument)
          |> List.wrap()
          |> Enum.uniq()

        attach_all(record, ids, opts, context)
      end)
    end

    defp attach_all(record, [], _opts, _context), do: {:ok, record}

    defp attach_all(record, ids, opts, context) do
      resource = record.__struct__
      context_opts = Ash.Context.to_opts(context)
      uploader = Upload.uploader(context.actor)

      Enum.reduce_while(ids, {:ok, record}, fn id, {:ok, record} ->
        with {:ok, blob} <- blob(resource, id, uploader, context_opts),
             :ok <- unattached(resource, blob, context_opts),
             {:ok, _attachment} <- attach(record, opts[:attachment], blob, context_opts) do
          {:cont, {:ok, record}}
        else
          {:error, message} when is_binary(message) ->
            {:halt,
             {:error,
              Ash.Error.Changes.InvalidArgument.exception(
                field: opts[:argument],
                message: message
              )}}

          {:error, error} ->
            {:halt, {:error, error}}
        end
      end)
    end

    defp blob(resource, id, uploader, context_opts) do
      blob_resource = AshStorage.Info.storage_blob_resource!(resource)

      case Ash.get(blob_resource, id, context_opts) do
        {:ok, blob} -> owned(blob, uploader)
        {:error, _} -> {:error, "no such file"}
      end
    end

    defp owned(blob, uploader) do
      case Map.get(blob.metadata || %{}, Upload.uploader_key()) do
        nil -> {:error, "not a file uploaded for a new record"}
        ^uploader -> {:ok, blob}
        _other -> {:error, "not a file that you uploaded"}
      end
    end

    defp unattached(resource, blob, context_opts) do
      if Upload.attached?(resource, blob, context_opts),
        do: {:error, "already attached"},
        else: :ok
    end

    # As AshStorage attaches: by the attachment resource's `belongs_to` of
    # the record's resource, else by the record's type and id.
    defp attach(record, name, blob, context_opts) do
      resource = record.__struct__
      attachment_resource = AshStorage.Info.storage_attachment_resource!(resource)
      record_id = to_string(record.id)

      parent =
        attachment_resource
        |> Spark.Dsl.Extension.get_entities([:attachment])
        |> Enum.find(&(Map.get(&1, :resource) == resource))

      params =
        if parent do
          %{
            :name => to_string(name),
            String.to_existing_atom("#{parent.name}_id") => record_id,
            :blob_id => blob.id
          }
        else
          %{
            name: to_string(name),
            record_type: to_string(resource),
            record_id: record_id,
            blob_id: blob.id
          }
        end

      Ash.create(attachment_resource, params, Keyword.put(context_opts, :action, :create))
    end
  end
end
