defmodule BreweryWeb.RequireUser do
  @moduledoc """
  A signed-in user is required: the pages go to the sign-in page, the JSON
  endpoints (the RPC, the companion) answer 401.
  """
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(format), do: format

  @impl true
  def call(%{assigns: %{current_user: %{}}} = conn, _format), do: conn

  def call(conn, :json) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(401, ~s({"error":"not signed in"}))
    |> halt()
  end

  def call(conn, :html) do
    conn
    |> Phoenix.Controller.redirect(to: "/sign-in")
    |> halt()
  end
end
