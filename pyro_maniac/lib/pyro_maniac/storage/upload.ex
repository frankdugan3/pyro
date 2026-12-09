if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Storage.Upload do
    @moduledoc """
    A file uploaded before its record exists (`PyroManiac.Storage.upload/3`):
    the bytes go to the attachment's service, and a blob of the resource's
    blob resource keeps them, marked with the actor who uploaded them
    (its metadata's `"pyro_maniac_uploader"`). The record takes the blob
    later, by its id, through an action with
    `PyroManiac.Storage.AttachBlobs`; only that actor may attach it.

    A blob that no action attaches stays without an attachment: the user
    who uploaded it may purge it at once (`discard/4`, a file removed from
    the composer), and `PyroManiac.Storage.purge_unattached/2` purges the
    ones that stayed unattached for long.
    """
    @moduledoc group: "PyroManiac"

    require Ash.Query

    alias AshStorage.Service.Context

    @uploader "pyro_maniac_uploader"

    @doc "The key of the blob's metadata that holds the id of the actor who uploaded it."
    def uploader_key, do: @uploader

    @doc "The id of an actor as a blob's uploader, or nil."
    def uploader(nil), do: nil

    def uploader(actor) do
      case Map.get(actor, :id) do
        nil -> nil
        id -> to_string(id)
      end
    end

    @doc """
    The action of `resource` that attaches uploaded blobs to the attachment
    `name`: a create or update action with `PyroManiac.Storage.AttachBlobs`
    for it (a create first), or nil.
    """
    def attaching_action(resource, name) do
      resource
      |> Ash.Resource.Info.actions()
      |> Enum.filter(&(&1.type in [:create, :update] and attaches?(&1, name)))
      |> Enum.sort_by(&(&1.type != :create))
      |> List.first()
    end

    @doc "The argument of `action` that takes the blob ids of the attachment `name`, or nil."
    def blob_argument(action, name) do
      Enum.find_value(action.changes, fn
        %{change: {PyroManiac.Storage.AttachBlobs, opts}} ->
          if opts[:attachment] == name, do: opts[:argument]

        _ ->
          nil
      end)
    end

    defp attaches?(action, name), do: blob_argument(action, name) != nil

    @doc """
    Stores an uploaded file (`Plug.Upload`) for the attachment `name` of
    `resource`: uploads its bytes to the attachment's service and creates
    the blob with the actor's scope. Returns `{:ok, blob}`.
    """
    def store(resource, name, upload, scope) do
      with {:ok, attachment} <- AshStorage.Info.attachment(resource, name),
           {:ok, {service, service_opts}} <-
             AshStorage.Info.service_for_attachment(resource, attachment) do
        data = File.read!(upload.path)
        filename = upload.filename
        content_type = upload.content_type || "application/octet-stream"
        checksum = :md5 |> :crypto.hash(data) |> Base.encode64()

        ctx =
          service_opts
          |> Context.new(
            resource: resource,
            attachment: attachment,
            actor: scope.actor,
            tenant: scope.tenant
          )
          |> Context.put_expected_md5(checksum)
          |> Context.put_blob_metadata(content_type: content_type, filename: filename)

        with {:ok, key} <- storage_key(attachment, ctx),
             {:ok, extra} <- uploaded(service.upload(key, data, ctx)) do
          attrs =
            Map.merge(
              %{
                key: key,
                filename: filename,
                content_type: content_type,
                byte_size: byte_size(data),
                checksum: "md5:" <> checksum,
                service_name: service,
                service_opts: persistable(service, service_opts),
                metadata: %{@uploader => uploader(scope.actor)}
              },
              extra
            )

          # AshStorage's `:create_blob` takes no input: the attributes are
          # forced, as AshStorage's own rows are, and the file is stored.
          opts = [actor: scope.actor, tenant: scope.tenant, context: scope.context || %{}]

          resource
          |> AshStorage.Info.storage_blob_resource!()
          |> Ash.Changeset.for_create(:create_blob, %{}, opts)
          |> Ash.Changeset.force_change_attributes(Map.put(attrs, :state, :stored))
          |> Ash.create(opts)
        end
      else
        :error -> {:error, "no storage service for #{inspect(name)}"}
        {:error, error} -> {:error, error}
      end
    end

    @doc """
    Purges a blob that the actor uploaded for the attachment `name` of
    `resource` and that no record has: AshStorage's `purge_blob`, which
    deletes the row and the file in the storage service, with the actor's
    scope. Returns `:ok`, or `{:error, status, message}`: 404 for no such
    blob, 403 for a blob of another user (or one not uploaded through
    `store/4`), 409 for an attached one.
    """
    def discard(resource, name, blob_id, scope) do
      opts = [actor: scope.actor, tenant: scope.tenant, context: scope.context || %{}]

      with {:ok, _attachment} <- AshStorage.Info.attachment(resource, name),
           blob_resource = AshStorage.Info.storage_blob_resource!(resource),
           {:ok, blob} <- get_blob(blob_resource, blob_id, opts),
           :ok <- mine(blob, uploader(scope.actor)),
           false <- attached?(resource, blob, opts) do
        case Ash.destroy(blob, Keyword.put(opts, :action, :purge_blob)) do
          :ok -> :ok
          {:ok, _} -> :ok
          {:error, error} -> {:error, 422, PyroManiac.Storage.error_message(error)}
        end
      else
        :error -> {:error, 404, "no attachment #{inspect(name)}"}
        true -> {:error, 409, "the file is attached"}
        {:error, _status, _message} = error -> error
      end
    end

    defp get_blob(blob_resource, id, opts) do
      case Ash.get(blob_resource, id, opts) do
        {:ok, blob} -> {:ok, blob}
        {:error, _} -> {:error, 404, "no such file"}
      end
    end

    defp mine(_blob, nil), do: {:error, 403, "You cannot do this."}

    defp mine(blob, uploader) do
      if Map.get(blob.metadata || %{}, @uploader) == uploader,
        do: :ok,
        else: {:error, 403, "You cannot do this."}
    end

    @doc """
    Whether a record has the blob: an attachment of `resource`'s attachment
    resource names it. Reads with `opts` (`:actor`, `:tenant`).
    """
    def attached?(resource, blob, opts) do
      resource
      |> AshStorage.Info.storage_attachment_resource!()
      |> Ash.Query.filter(blob_id == ^blob.id)
      |> Ash.exists?(Keyword.take(opts, [:actor, :tenant, :authorize?, :tracer]))
    end

    # AshStorage's `resolve_key/3` returns `{:ok, key}` (or an error for a
    # key that breaks `AshStorage.Key`'s rules); before, it returned the key.
    defp storage_key(attachment, ctx) do
      case AshStorage.resolve_key(attachment, ctx, nil) do
        {:ok, key} -> {:ok, key}
        {:error, _} = error -> error
        key when is_binary(key) -> {:ok, key}
      end
    end

    defp uploaded(:ok), do: {:ok, %{}}
    defp uploaded({:ok, attrs}) when is_map(attrs), do: {:ok, attrs}
    defp uploaded({:error, _} = error), do: error

    defp persistable(service, service_opts) do
      if function_exported?(service, :service_opts_fields, 0),
        do:
          service_opts |> Keyword.take(Keyword.keys(service.service_opts_fields())) |> Map.new(),
        else: %{}
    end
  end
end
