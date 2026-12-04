defmodule BreweryWeb.SessionTest do
  @moduledoc """
  The pages of the app need a session: without one, a page goes to the
  sign-in. (No browser: the server answers with the redirect.)
  """
  use BreweryWeb.ConnCase, async: true

  test "a page without a session goes to the sign-in", %{conn: conn} do
    for path <- ["/", "/batches", "/recipes?card=x"] do
      assert redirected_to(get(conn, path)) =~ "/sign-in"
    end
  end
end
