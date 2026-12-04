defmodule BreweryWeb.Router do
  use BreweryWeb, :router

  use AshAuthentication.Phoenix.Router

  import AshAuthentication.Plug.Helpers

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {BreweryWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :load_from_session
    plug :set_actor, :user
  end

  # The JSON endpoints of the Solid interface: the AshTypescript RPC and the
  # companion of PyroManiac.Solid. The session and the CSRF token of the page,
  # and the page's locale in the Ash context of every read and action.
  pipeline :rpc do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
    plug :load_from_session
    plug :set_actor, :user
    plug BreweryWeb.RequireUser, :json
    plug PyroManiac.Solid.Locale
  end

  # The Gettext catalogs for the browser (GET /pyro/locale/de/pyro_maniac.json):
  # public texts, no session.
  pipeline :locale do
    plug :accepts, ["json"]
  end

  pipeline :signed_in do
    plug BreweryWeb.RequireUser, :html
  end

  scope "/rpc", BreweryWeb do
    pipe_through :rpc

    post "/run", AshTypescriptRpcController, :run
    post "/validate", AshTypescriptRpcController, :validate
  end

  scope "/" do
    pipe_through :locale

    forward "/pyro/locale", Pyro.Components.Live.Locale.Plug, gettext: BreweryWeb.Gettext
  end

  scope "/" do
    pipe_through :rpc

    # The uploads of the attachments (AshStorage), before the companion.
    forward "/pyro_maniac/storage", PyroManiac.Storage.Plug, otp_app: :brewery

    forward "/pyro_maniac", PyroManiac.Solid.Plug,
      otp_app: :brewery,
      markdown_preview: {BreweryWeb.PyroManiac, :markdown}
  end

  # The files of the attachments (AshStorage), and the files of the exports
  # (PyroManiac.Exports, each to its owner), for a signed-in user.
  scope "/" do
    pipe_through [:browser, :signed_in]

    forward "/exports", PyroManiac.Exports.Plug, resource: Brewery.Production.ExportFile

    forward "/storage", AshStorage.Plug.DiskServe, root: "priv/storage", inline: :images
  end

  scope "/", BreweryWeb do
    pipe_through :browser

    auth_routes AuthController, Brewery.Accounts.User, path: "/auth"

    sign_out_route AuthController, "/sign-out",
      on_mount: [BreweryWeb.Hooks.AllowEctoSandbox],
      overrides: [BreweryWeb.AuthOverrides, AshAuthentication.Phoenix.Overrides.Default]

    sign_in_route register_path: "/register",
                  reset_path: "/reset",
                  auth_routes_prefix: "/auth",
                  on_mount: [
                    BreweryWeb.Hooks.AllowEctoSandbox,
                    {BreweryWeb.LiveUserAuth, :live_no_user}
                  ],
                  overrides: [
                    BreweryWeb.AuthOverrides,
                    AshAuthentication.Phoenix.Overrides.Default
                  ]

    reset_route auth_routes_prefix: "/auth",
                on_mount: [BreweryWeb.Hooks.AllowEctoSandbox],
                overrides: [BreweryWeb.AuthOverrides, AshAuthentication.Phoenix.Overrides.Default]
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:brewery, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: BreweryWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end

    # The server of the navigation editor: a move rewrites
    # lib/brewery_web/navigation.ex.
    scope "/dev" do
      pipe_through :rpc

      forward "/navigation_editor", PyroManiac.Solid.NavigationEditor, otp_app: :brewery
    end
  end

  # The Solid interface: every other page is the single-page app.
  scope "/", BreweryWeb do
    pipe_through [:browser, :signed_in]

    get "/*path", PageController, :app
  end
end
