defmodule Pyro.Studio.Web.Router do
  use Pyro.Studio.Web, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {Pyro.Studio.Web.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  # A LiveView preview connects a LiveSocket, which needs the session.
  pipeline :preview do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :protect_from_forgery
  end

  # Posts from the Studio page. The page's CSRF token (x-csrf-token header)
  # proves that the request comes from it.
  pipeline :page_post do
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/annotations", Pyro.Studio.Web do
    pipe_through :page_post

    post "/", AnnotationController, :create
  end

  scope "/preview", Pyro.Studio.Web do
    pipe_through :preview

    get "/:component/:story/:cell", PreviewController, :show
  end

  # The bundle that renders the Solid previews.
  scope "/preview-assets", Pyro.Studio.Web do
    get "/solid.js", PreviewController, :solid
    get "/live-hooks.js", PreviewController, :live_hooks
  end

  # Uploads from the Studio page. The one-time token in each request is the
  # credential, so there is no session and no CSRF token.
  scope "/capture", Pyro.Studio.Web do
    post "/:id", CaptureController, :upload
  end

  # axe-core for the a11y_audit tool. The capture stage loads it into a
  # preview frame only while an audit runs.
  scope "/vendor/axe-core", Pyro.Studio.Web do
    get "/axe.min.js", AxeController, :show
  end

  # The syntax highlighting of the code tabs (Pyro.Studio.Highlight).
  scope "/", Pyro.Studio.Web do
    get "/highlight.css", HighlightController, :show
  end

  # The MCP server (Pyro.Studio.MCP.Server), run by the Runtime that the
  # application supervises.
  forward "/mcp", Arbor.MCP.HttpPlug, runtime: Pyro.Studio.MCP.Runtime

  scope "/", Pyro.Studio.Web do
    pipe_through :browser

    live "/", StudioLive, :index
    live "/design", DesignLive, :index
    live "/plans", PlansLive, :index
    live "/plans/*path", PlansLive, :show
  end
end
