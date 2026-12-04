defmodule Pyro.Studio.Web.PreviewLayout do
  @moduledoc """
  The root layout of a LiveView preview (`Pyro.Studio.Web.PreviewLive`):
  the shell of every preview page (`PreviewController.shell/7`), then
  Phoenix, LiveView and the library's hooks (`/preview-assets/live-hooks.js`),
  and a LiveSocket with those hooks.

  The cell is rendered once the socket has mounted it, so its hooks ran. A
  component event that the LiveView receives is recorded in
  `window.__pyroEvents` (`{type, detail}`), as the Solid preview records
  its handlers' calls, for the behavior specs. `window.__pyroSetProps(props)`
  sends a spec's `set_props` to the LiveView, which renders the cell again.
  """

  use Phoenix.Component

  @boot """
  (() => {
    window.__pyroEvents = [];
    window.addEventListener("phx:pyro:emitted", (e) => window.__pyroEvents.push(e.detail));
    const token = document.querySelector("meta[name='csrf-token']").getAttribute("content");
    const socket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
      hooks: window.__pyroLiveHooks || {},
      params: { _csrf_token: token },
    });
    let done = false;
    const rendered = (error) => { if (!done) { done = true; window.__pyroRendered?.(error); } };
    window.addEventListener("phx:pyro:mounted", () => requestAnimationFrame(() => rendered()), { once: true });
    setTimeout(() => rendered("the LiveView preview did not connect"), 5000);
    socket.connect();
    window.liveSocket = socket;
    // A behavior spec's `set_props`: the LiveView renders the cell again
    // with the props (snake_case names) merged in.
    window.__pyroSetProps = (props) =>
      socket.execJS(document.querySelector("[data-phx-session]"), JSON.stringify([["push", { event: "pyro:set_props", value: { props } }]]));
  })();
  """

  def root(assigns) do
    assigns = assign(assigns, :boot, @boot)

    ~H"""
    <!doctype html>
    <html lang="en" {@shell.attrs}>
      <head>
        {Phoenix.HTML.raw(@shell.head)}
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <script src="/vendor/phoenix/phoenix.min.js">
        </script>
        <script src="/vendor/phoenix_live_view/phoenix_live_view.min.js">
        </script>
        <script src="/preview-assets/live-hooks.js">
        </script>
        <script>
          <%= Phoenix.HTML.raw(@boot) %>
        </script>
      </head>
      <body>
        <div id="pyro-preview">{@inner_content}</div>
      </body>
    </html>
    """
  end
end
