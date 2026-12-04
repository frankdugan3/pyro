if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Storage do
    @moduledoc """
    The upload of a file to an attachment of a record, with AshStorage.
    Available only when AshStorage is a dependency.

    A JSON RPC cannot carry a file, so a renderer that runs its actions over
    RPC (AshTypescript) uploads with a multipart request to
    `PyroManiac.Storage.Plug`. The upload runs the `attach_<name>` action of
    AshStorage on the record, with the actor and its policies. Detach and
    purge are normal actions.

    Only an AshStorage attachment of a resource of the application with
    `PyroManiac.Resource` can get a file; the names of the client never
    make an atom. The `attach_<name>` action runs with the actor, so the
    policies of the resource decide who uploads.
    """
    @moduledoc group: "PyroManiac"

    require Logger

    @type scope :: %{actor: term(), tenant: term(), context: map()}
    @type result :: {:ok, map()} | {:error, pos_integer(), String.t()}

    @doc """
    Attaches an uploaded file to a record.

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
            content_type: upload.content_type || "application/octet-stream"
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
