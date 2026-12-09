defmodule PyroManiac.Solid.Plug do
  @moduledoc """
  The companion endpoints of the Solid client (`PyroManiac.Solid.Companion`).

  Forward a path of the router to it, in a pipeline with the session, the
  actor (for example `load_from_session` of AshAuthentication), and the CSRF
  protection, as the AshTypescript RPC endpoints. The texts that the
  companion builds (errors) are in the locale of the `x-pyro-locale` header
  that the client sends:

      scope "/" do
        pipe_through :browser
        forward "/pyro_maniac", PyroManiac.Solid.Plug, otp_app: :my_app
      end

  Each endpoint is a `POST` with a JSON body, and answers JSON. The actor,
  the tenant, and the context come from `Ash.PlugHelpers` (the same as the
  RPC endpoints of AshTypescript). A resource is its module name
  (`"MyApp.Batch"`): a resource of the application with
  `PyroManiac.Resource`.

  | Path | Function |
  |---|---|
  | `/can` | `PyroManiac.Solid.Companion.can/3` |
  | `/chips` | `PyroManiac.Solid.Companion.chips/3` |
  | `/nav` | `PyroManiac.Solid.Companion.nav/3` |
  | `/nav_counts` | `PyroManiac.Solid.Companion.nav_counts/3` |
  | `/page` | `PyroManiac.Solid.Companion.page/3` |
  | `/lanes` | `PyroManiac.Solid.Companion.lanes/3` |
  | `/options` | `PyroManiac.Solid.Companion.options/3` |
  | `/presets` | `PyroManiac.Solid.Companion.presets/3` |
  | `/preview` | `PyroManiac.Solid.Companion.preview/3` (a Markdown preview) |

  Options:

  - `otp_app`: the application of the resources (else `config
    :pyro_maniac_solid, :otp_app`).
  - `markdown_preview`: `{Module, :function}`, the HTML of a Markdown
    preview (`PyroManiac.Inputs.Markdown.preview/3`), called with the text
    and the scope.

  The moves (`PyroManiac.Ordering`, `PyroManiac.KanBan`) and the bulk
  actions (`PyroManiac.Bulk.Rpc`) run over RPC. The uploads go to
  `PyroManiac.Storage.Plug` (by default the client posts to
  `/pyro_maniac/storage/attach`; forward that path before this one).
  """
  @behaviour Plug

  import Plug.Conn

  alias PyroManiac.Solid.Companion

  @endpoints %{
    "can" => :can,
    "chips" => :chips,
    "nav" => :nav,
    "nav_counts" => :nav_counts,
    "page" => :page,
    "lanes" => :lanes,
    "options" => :options,
    "presets" => :presets,
    "preview" => :preview
  }

  @impl Plug
  def init(opts) do
    %{
      otp_app:
        Keyword.get(opts, :otp_app) || PyroManiac.Solid.otp_app() ||
          raise(ArgumentError, "otp_app is required"),
      markdown_preview: Keyword.get(opts, :markdown_preview)
    }
  end

  @impl Plug
  def call(%Plug.Conn{method: "POST", path_info: [name]} = conn, config) do
    case Map.fetch(@endpoints, name) do
      {:ok, function} ->
        conn = ensure_params(conn)
        scope = scope(conn)
        put_locale(conn)
        first = if function == :preview, do: config.markdown_preview, else: config.otp_app

        case apply(Companion, function, [first, conn.body_params, scope]) do
          {:ok, data} -> json(conn, 200, data)
          {:error, status, message} -> json(conn, status, %{"error" => message})
        end

      :error ->
        json(conn, 404, %{"error" => "no endpoint #{name}"})
    end
  end

  def call(conn, _opts), do: json(conn, 404, %{"error" => "not found"})

  @doc "The scope of a request: the actor, the tenant, and the context of `Ash.PlugHelpers`."

  def scope(conn) do
    %{
      actor: Ash.PlugHelpers.get_actor(conn),
      tenant: Ash.PlugHelpers.get_tenant(conn),
      context: Ash.PlugHelpers.get_context(conn) || %{}
    }
  end

  @doc """
  Puts the locale of the request for the texts that the companion builds
  (`PyroManiac.Gettext.put_locale/1`): the `x-pyro-locale` header, which the
  client sends with the locale of the page. A locale that the app's Gettext
  backend does not know is ignored.
  """
  def put_locale(conn) do
    case get_req_header(conn, "x-pyro-locale") do
      [locale | _] -> PyroManiac.Gettext.put_locale(locale)
      [] -> nil
    end
  end

  defp ensure_params(%Plug.Conn{body_params: %Plug.Conn.Unfetched{}} = conn) do
    Plug.Parsers.call(
      conn,
      Plug.Parsers.init(parsers: [:json, :multipart], json_decoder: Jason, pass: ["*/*"])
    )
  end

  defp ensure_params(conn), do: conn

  defp json(conn, status, data) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(data))
    |> halt()
  end
end
