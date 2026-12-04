defmodule Pyro.Studio.Web.Endpoint do
  use Phoenix.Endpoint, otp_app: :pyro_studio

  alias Pyro.Studio.Web

  @session_options [
    store: :cookie,
    key: "_pyro_studio_key",
    signing_salt: "yyQTuV9J",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  # The generated output root (stories.json, css/, live/, solid/...), read from disk on every
  # request and never cached.
  plug Plug.Static,
    at: "/dist",
    from: {Pyro.Studio, :dist_path, []},
    gzip: false,
    cache_control_for_etags: "no-store",
    headers: %{"cache-control" => "no-store"}

  plug Plug.Static,
    at: "/vendor/phoenix",
    from: {:phoenix, "priv/static"},
    only: ~w(phoenix.min.js),
    cache_control_for_etags: "no-cache"

  plug Plug.Static,
    at: "/vendor/phoenix_live_view",
    from: {:phoenix_live_view, "priv/static"},
    only: ~w(phoenix_live_view.min.js),
    cache_control_for_etags: "no-cache"

  plug Plug.Static,
    at: "/",
    from: :pyro_studio,
    gzip: false,
    only: Web.static_paths(),
    cache_control_for_etags: "no-cache"

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
  end

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug Pyro.Studio.Web.Router
end
