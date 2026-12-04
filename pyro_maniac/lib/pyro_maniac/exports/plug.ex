if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Exports.Plug do
    @moduledoc """
    The downloads of `PyroManiac.Exports`: `GET /<id>` sends the file of an
    export that is ready, read with the actor (only its owner reads it), from
    its AshStorage service. Any other file, or another user's, is a 404.

    Forward the `download_path` of the resource to it, in a pipeline with the
    session and the actor (for example `load_from_session` of
    AshAuthentication):

        scope "/" do
          pipe_through :browser
          forward "/exports", PyroManiac.Exports.Plug, resource: MyApp.Accounts.ExportFile
        end

    The actor, the tenant, and the context come from `Ash.PlugHelpers`.
    """
    @moduledoc group: "PyroManiac"

    @behaviour Plug

    import Plug.Conn

    require Ash.Query

    @impl Plug
    def init(opts) do
      %{resource: Keyword.get(opts, :resource) || raise(ArgumentError, "resource is required")}
    end

    @impl Plug
    def call(%Plug.Conn{method: "GET", path_info: [id]} = conn, %{resource: resource}) do
      opts = [
        actor: Ash.PlugHelpers.get_actor(conn),
        tenant: Ash.PlugHelpers.get_tenant(conn),
        context: Ash.PlugHelpers.get_context(conn) || %{}
      ]

      with {:ok, _} <- Ecto.UUID.cast(id),
           {:ok, %{state: :ready, file: %{blob: blob}} = file} when not is_nil(blob) <-
             resource
             |> Ash.Query.for_read(:read, %{}, opts)
             |> Ash.Query.filter(id == ^id)
             |> Ash.Query.select([:state, :filename, :content_type])
             |> Ash.Query.load(file: :blob)
             |> Ash.read_one(opts),
           {:ok, data} <-
             AshStorage.Operations.download(blob, Keyword.take(opts, [:actor, :tenant])) do
        conn
        |> put_resp_content_type(file.content_type || "application/octet-stream", nil)
        |> put_resp_header(
          "content-disposition",
          ~s(attachment; filename="#{safe(file.filename)}")
        )
        |> put_resp_header("cache-control", "private, no-store")
        |> send_resp(200, data)
        |> halt()
      else
        _ -> not_found(conn)
      end
    end

    def call(conn, _opts), do: not_found(conn)

    defp not_found(conn) do
      conn |> send_resp(404, "Not found") |> halt()
    end

    defp safe(nil), do: "export"
    defp safe(name), do: String.replace(name, ~r/[^\w.\- ]/u, "_")
  end
end
