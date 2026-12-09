if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Storage do
    @moduledoc """
    The upload of a file to an attachment of a record, with AshStorage.
    Available only when AshStorage is a dependency.

    A JSON RPC cannot carry a file, so a renderer that runs its actions over
    RPC (AshTypescript) uploads with a multipart request to
    `PyroManiac.Storage.Plug`. The upload runs the `attach_<name>` action of
    AshStorage on the record, with the actor and its policies; `detach/3`
    runs its `detach_<name>` for a generated form, which has no RPC action
    for it. Purge is a normal action. `upload/3` stores a file for a record
    that does not exist yet, which its create attaches by the blob's id.

    Only an AshStorage attachment of a resource of the application with
    `PyroManiac.Resource` can get a file; the names of the client never
    make an atom. The `attach_<name>` action runs with the actor, so the
    policies of the resource decide who uploads.
    """
    @moduledoc group: "PyroManiac"

    require Ash.Expr
    require Ash.Query
    require Logger

    @type scope :: %{actor: term(), tenant: term(), context: map()}
    @type result :: {:ok, map()} | {:error, pos_integer(), String.t()}

    @doc """
    Attaches an uploaded file to a record. Its blob is marked with the
    actor's id (metadata `"pyro_maniac_uploader"`), so `:activity` names who
    attached it.

    Params: `resource` (the name of the resource, `"MyApp.Recipe"`), `id`,
    `attachment` (the name of the AshStorage attachment), and `file` (a
    `Plug.Upload`).
    """

    def attach(otp_app, params, scope) do
      with {:ok, resource} <- resource(otp_app, params["resource"]),
           {:ok, name} <- attachment_of(resource, params["attachment"]),
           {:ok, upload} <- upload(params["file"]),
           {:ok, record} <- get_record(resource, params["id"], scope) do
        record
        |> Ash.Changeset.for_update(
          :"attach_#{name}",
          %{
            io: upload,
            filename: upload.filename,
            content_type: upload.content_type || "application/octet-stream",
            metadata: uploader_metadata(scope.actor)
          },
          opts(scope)
        )
        |> Ash.update(opts(scope))
        |> case do
          {:ok, _record} -> {:ok, %{"ok" => true}}
          {:error, error} -> {:error, 422, error_message(error)}
        end
      end
    end

    @doc """
    Uploads a file for a record that does not exist yet (a comment being
    written): stores it as a blob of the attachment, marked as the actor's
    (`PyroManiac.Storage.Upload`), and answers its `id`, `name`, `size` and
    `content_type`. The action that creates the record takes the ids
    (`PyroManiac.Storage.AttachBlobs`), so the resource needs such an
    action for the attachment, and the actor must be allowed to run it.

    Params: `resource`, `attachment` and `file`, as for `attach/3`.
    """

    def upload(otp_app, params, scope) do
      with {:ok, resource} <- resource(otp_app, params["resource"]),
           {:ok, name} <- attachment_of(resource, params["attachment"]),
           {:ok, upload} <- upload(params["file"]),
           {:ok, action} <- attaching_action(resource, name),
           :ok <- may_run(resource, action, scope) do
        case PyroManiac.Storage.Upload.store(resource, name, upload, scope) do
          {:ok, blob} ->
            {:ok,
             %{
               "id" => to_string(blob.id),
               "name" => blob.filename,
               "size" => blob.byte_size,
               "content_type" => blob.content_type
             }}

          {:error, error} when is_binary(error) ->
            Logger.error("PyroManiac: " <> error)
            {:error, 422, "The action failed."}

          {:error, error} ->
            {:error, 422, error_message(error)}
        end
      end
    end

    defp attaching_action(resource, name) do
      case PyroManiac.Storage.Upload.attaching_action(resource, name) do
        nil -> {:error, 404, "no action attaches uploaded files to #{inspect(name)}"}
        action -> {:ok, action}
      end
    end

    defp may_run(resource, action, scope) do
      if Ash.can?({resource, action.name}, scope.actor,
           tenant: scope.tenant,
           context: scope.context || %{},
           run_queries?: false
         ),
         do: :ok,
         else: {:error, 403, "You cannot do this."}
    end

    @doc """
    Detaches a file from a record: the `detach_<name>` action of AshStorage,
    with the actor, which drops the attachment and keeps the blob.

    Params: `resource`, `id`, `attachment` (as for `attach/3`), and
    `blob_id`, the file's blob.
    """

    def detach(otp_app, params, scope) do
      with {:ok, resource} <- resource(otp_app, params["resource"]),
           {:ok, name} <- attachment_of(resource, params["attachment"]),
           {:ok, blob_id} <- blob_id(params["blob_id"]),
           {:ok, record} <- get_record(resource, params["id"], scope) do
        record
        |> Ash.Changeset.for_update(:"detach_#{name}", %{blob_id: blob_id}, opts(scope))
        |> Ash.update(opts(scope))
        |> case do
          {:ok, _record} -> {:ok, %{"ok" => true}}
          {:error, error} -> {:error, 422, error_message(error)}
        end
      end
    end

    @doc """
    Purges a file that `upload/3` stored and no record has yet (the user
    removed it from a comment's composer): the blob and its file in the
    storage service, only for the actor who uploaded it
    (`PyroManiac.Storage.Upload.discard/4`).

    Params: `resource`, `attachment` (as for `upload/3`), and `blob_id`.
    """

    def discard(otp_app, params, scope) do
      with {:ok, resource} <- resource(otp_app, params["resource"]),
           {:ok, name} <- attachment_of(resource, params["attachment"]),
           {:ok, blob_id} <- blob_id(params["blob_id"]),
           :ok <- PyroManiac.Storage.Upload.discard(resource, name, blob_id, scope) do
        {:ok, %{"ok" => true}}
      end
    end

    @doc """
    Purges the files that were uploaded for a record (`upload/3`) and never
    attached: every blob of `blob_resource` with the uploader's mark in its
    metadata (`"pyro_maniac_uploader"`), no attachment, and created before
    `older_than` (default `{24, :hour}`; a unit of `ago/2`). Each runs
    AshStorage's `purge_blob`, which deletes the row and the file in the
    storage service. Returns `{:ok, count}` of the purged blobs, or the
    first error of a purge (a failed read raises).

    The blob resource needs `create_timestamp :inserted_at` (AshStorage adds
    no timestamp). The attachments are those of the attachment resources
    whose `blob_resource` it is, in its domain and the `ash_domains` of its
    `otp_app`; `attachment_resources:` names them instead. `actor:`,
    `tenant:`, `context:` and `authorize?:` go to the read and the purge.
    Schedule it (an AshOban scheduled action, a cron job).
    """

    def purge_unattached(blob_resource, opts \\ []) do
      {amount, unit} = Keyword.get(opts, :older_than, {24, :hour})
      ash_opts = Keyword.take(opts, [:actor, :tenant, :context, :authorize?])

      if !Ash.Resource.Info.attribute(blob_resource, :inserted_at) do
        raise ArgumentError,
              "#{inspect(blob_resource)} has no `inserted_at`: add `create_timestamp :inserted_at` to its attributes, and generate its migration."
      end

      attached =
        opts
        |> Keyword.get_lazy(:attachment_resources, fn -> attachment_resources(blob_resource) end)
        |> Enum.map(fn attachment ->
          %Ash.Query.Exists{
            path: [],
            resource: attachment,
            expr: Ash.Expr.expr(blob_id == parent(id)),
            at_path: [],
            related?: false
          }
        end)

      query =
        blob_resource
        |> Ash.Query.filter(
          not is_nil(metadata[:pyro_maniac_uploader]) and
            inserted_at < ago(^amount, ^unit)
        )
        |> then(fn query ->
          Enum.reduce(attached, query, &Ash.Query.filter(&2, not (^&1)))
        end)

      # AshStorage's read requires a page: the blobs come in a stream of pages.
      query
      |> Ash.stream!(Keyword.put(ash_opts, :batch_size, 100))
      |> Enum.to_list()
      |> Enum.reduce_while({:ok, 0}, fn blob, {:ok, count} ->
        case Ash.destroy(blob, Keyword.put(ash_opts, :action, :purge_blob)) do
          :ok -> {:cont, {:ok, count + 1}}
          {:error, error} -> {:halt, {:error, error}}
        end
      end)
    end

    defp attachment_resources(blob_resource) do
      otp_app = Spark.Dsl.Extension.get_persisted(blob_resource, :otp_app)

      domains =
        [Ash.Resource.Info.domain(blob_resource)] ++
          if(otp_app, do: Application.get_env(otp_app, :ash_domains, []), else: [])

      domains
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.flat_map(&Ash.Domain.Info.resources/1)
      |> Enum.uniq()
      |> Enum.filter(fn resource ->
        AshStorage.AttachmentResource in Spark.extensions(resource) and
          Spark.Dsl.Extension.get_opt(resource, [:attachment], :blob_resource) == blob_resource
      end)
    end

    defp uploader_metadata(actor) do
      case PyroManiac.Storage.Upload.uploader(actor) do
        nil -> %{}
        id -> %{PyroManiac.Storage.Upload.uploader_key() => id}
      end
    end

    defp blob_id(id) when is_binary(id) and id != "", do: {:ok, id}
    defp blob_id(_id), do: {:error, 400, "blob_id is required"}

    @doc """
    The message of an error for a client: the messages of an invalid input
    (without the bread crumbs of Ash), or "You cannot do this." for a
    forbidden action. Any other error (a bug, the database) is logged, and the
    client gets "The action failed." and no detail of the server.

        iex> PyroManiac.Storage.error_message(Ash.Error.Forbidden.exception([]))
        "You cannot do this."
    """

    def error_message(error) do
      case Ash.Error.to_error_class(error) do
        %Ash.Error.Invalid{errors: errors} ->
          errors |> Enum.map(&clean_message/1) |> Enum.uniq() |> Enum.join(" ")

        %Ash.Error.Forbidden{} ->
          "You cannot do this."

        other ->
          Logger.error("PyroManiac: " <> Exception.format(:error, other))
          "The action failed."
      end
    end

    defp clean_message(error) do
      error
      |> Exception.message()
      |> String.replace(~r/\A\s*Bread Crumbs:\n(?:[ \t]+>.*\n)*\s*/, "")
      |> String.trim()
    end

    @doc """
    The resource of `otp_app` with the name `name` (`"MyApp.Recipe"`) whose
    files can be uploaded: an Ash resource with `PyroManiac.Resource` and
    `AshStorage`, else `nil`. The name of the client never makes an atom.
    """

    def find_resource(otp_app, name) when is_binary(name) do
      otp_app
      |> PyroManiac.Helpers.app_modules()
      |> Enum.find(&(inspect(&1) == name and storage_resource?(&1)))
    end

    def find_resource(_otp_app, _name), do: nil

    defp storage_resource?(module) do
      Code.ensure_loaded?(module) and Ash.Resource.Info.resource?(module) and
        PyroManiac.Resource in Spark.extensions(module) and AshStorage in Spark.extensions(module)
    end

    defp resource(otp_app, name) when is_binary(name) do
      case find_resource(otp_app, name) do
        nil -> {:error, 404, "no resource #{inspect(name)}"}
        resource -> {:ok, resource}
      end
    end

    defp resource(_otp_app, _name), do: {:error, 400, "resource is required"}

    defp attachment_of(resource, name) when is_binary(name) do
      resource
      |> AshStorage.Info.attachments()
      |> Enum.find_value({:error, 404, "no attachment #{inspect(name)}"}, fn %{name: attachment} ->
        if Atom.to_string(attachment) == name, do: {:ok, attachment}
      end)
    end

    defp attachment_of(_resource, _name), do: {:error, 400, "attachment is required"}

    defp upload(%{__struct__: Plug.Upload} = upload), do: {:ok, upload}
    defp upload(_other), do: {:error, 400, "file is required"}

    defp get_record(resource, id, scope) when is_binary(id) do
      case Ash.get(resource, id, opts(scope)) do
        {:ok, record} -> {:ok, record}
        {:error, _} -> {:error, 404, "not found"}
      end
    end

    defp get_record(_resource, _id, _scope), do: {:error, 400, "id is required"}

    defp opts(scope),
      do: [actor: scope.actor, tenant: scope.tenant, context: scope.context || %{}]
  end
end
