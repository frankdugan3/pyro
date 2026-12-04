defmodule BreweryWeb.PageControllerTest do
  @moduledoc """
  The shell of the Solid app answers every route of the interface, but a
  missing file of a static directory is a 404: the browser would refuse the
  shell's HTML as a script or a stylesheet.
  """
  use BreweryWeb.ConnCase, async: true

  alias Brewery.Factory

  setup %{conn: conn} do
    admin = Factory.signed_in(Factory.user(:admin))

    conn =
      conn
      |> Phoenix.ConnTest.init_test_session(%{"user_token" => admin.__metadata__.token})

    %{conn: conn}
  end

  test "a route of the interface gets the shell", %{conn: conn} do
    assert html_response(get(conn, "/batches"), 200) =~ "/assets/app.js"
  end

  test "a missing file under a static directory is a 404", %{conn: conn} do
    assert response(get(conn, "/assets/chunks/gone-0000.js"), 404)
    assert response(get(conn, "/images/gone.png"), 404)
  end
end
