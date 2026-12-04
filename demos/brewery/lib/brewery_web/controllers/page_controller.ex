defmodule BreweryWeb.PageController do
  use BreweryWeb, :controller

  @static_dirs BreweryWeb.static_paths()

  @doc """
  The shell of the Solid app: every route of the interface. The app reads
  the current user from the document: the user as the templates read it
  (`actor`, `PyroManiac.App.actor/2`), with the Pyro scope of the user
  (its locale and time zone, `PyroManiac.Scope.pyro_scope/1`) and its saved
  preferences (`PyroManiac.Preferences.values/2`); the data comes from the
  RPC.

  A path under a static directory (`/assets/chunks/...`) is a file that
  the static plugs did not find, such as a chunk of a build that replaced
  it: a 404, not the shell, which the browser would refuse as a script or a
  stylesheet ("MIME type text/html").
  """
  def app(conn, %{"path" => [dir | _]}) when dir in @static_dirs,
    do: send_resp(conn, 404, "Not found")

  def app(conn, _params) do
    user = conn.assigns.current_user

    conn
    |> put_root_layout(false)
    |> put_layout(false)
    |> render(:app,
      user:
        BreweryWeb.UI
        |> PyroManiac.App.actor(user)
        |> put_session_data(user)
        |> Jason.encode!()
    )
  end

  defp put_session_data(nil, _user), do: nil

  defp put_session_data(actor, user) do
    actor
    |> Map.put("scope", PyroManiac.Scope.pyro_scope(%{actor: user}))
    |> Map.put(
      "preferences",
      PyroManiac.Preferences.values(Brewery.Accounts.UserPreferences, user)
    )
  end
end
