defmodule Pyro.Studio.Web.Layouts do
  @moduledoc """
  The root HTML layout of the Studio UI.

  A small inline script applies the stored color mode (`system`, `light` or `dark`)
  to `<html data-studio-theme>` before the stylesheet loads, so the page never
  flashes in the wrong mode.
  """

  use Pyro.Studio.Web, :html

  @theme_script """
  (function(){var m="system";try{m=localStorage.getItem("pyro-studio:theme")||m}catch(e){}if(m!=="light"&&m!=="dark")m="system";document.documentElement.setAttribute("data-studio-theme",m)})();
  """

  @doc "The inline script that applies the stored color mode before first paint."
  def theme_script, do: @theme_script

  def root(assigns) do
    assigns = assign(assigns, :theme_script, @theme_script)

    ~H"""
    <!DOCTYPE html>
    <html lang="en" data-studio-theme="system">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="color-scheme" content="light dark" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <title>Pyro Studio</title>
        <script>
          <%= raw(@theme_script) %>
        </script>
        <link rel="stylesheet" href="/studio/studio.css" />
        <link rel="stylesheet" href="/highlight.css" />
        <script defer src="/vendor/phoenix/phoenix.min.js">
        </script>
        <script defer src="/vendor/phoenix_live_view/phoenix_live_view.min.js">
        </script>
        <script type="module" src="/studio/app.js">
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end
