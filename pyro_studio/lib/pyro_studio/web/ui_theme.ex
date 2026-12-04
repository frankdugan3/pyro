defmodule Pyro.Studio.Web.UITheme do
  @moduledoc """
  The color mode of the Studio UI (System, Light, Dark), on every page.

  `on_mount/4` reads the stored mode from the socket's connect params
  (`ui_theme`, from `localStorage` in `app.js`) into the `ui_theme` assign
  and handles the `ui_theme` event, which `toggle/1` sends. The page applies
  the mode at once (`data-studio-theme` on `<html>`); the event stores it.
  """

  use Phoenix.Component

  import Phoenix.LiveView

  alias Phoenix.LiveView.JS

  @modes ~w(system light dark)

  @doc "The modes."
  def modes, do: @modes

  @doc false
  def on_mount(:default, _params, _session, socket) do
    mode =
      case connected?(socket) && get_connect_params(socket)["ui_theme"] do
        mode when mode in @modes -> mode
        _ -> "system"
      end

    {:cont,
     socket
     |> assign(ui_theme: mode)
     |> attach_hook(:ui_theme, :handle_event, &handle_event/3)}
  end

  defp handle_event("ui_theme", %{"mode" => mode}, socket) when mode in @modes,
    do: {:halt, socket |> assign(ui_theme: mode) |> push_event("studio:ui-theme", %{mode: mode})}

  defp handle_event("ui_theme", _params, socket), do: {:halt, socket}
  defp handle_event(_event, _params, socket), do: {:cont, socket}

  attr :mode, :string, required: true

  @doc "The System, Light and Dark buttons."
  def toggle(assigns) do
    assigns = assign(assigns, modes: @modes)

    ~H"""
    <div class="mode-toggle" role="group" aria-label="Color mode" id="ui-theme">
      <button
        :for={mode <- @modes}
        type="button"
        id={"ui-theme-#{mode}"}
        aria-pressed={to_string(@mode == mode)}
        phx-click={
          JS.set_attribute({"data-studio-theme", mode}, to: "html")
          |> JS.push("ui_theme", value: %{mode: mode})
        }
      >
        {String.capitalize(mode)}
      </button>
    </div>
    """
  end
end
