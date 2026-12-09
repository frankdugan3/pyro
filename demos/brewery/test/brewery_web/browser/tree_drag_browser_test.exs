defmodule BreweryWeb.Browser.TreeDragBrowserTest do
  @moduledoc """
  The tree of the ingredient categories in headless Chromium, moved by the
  pointer: a category's row dragged onto the middle of another category's
  line goes inside it (`:pm-reorder` on a TreeView), and stays there after a
  reload.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.IngredientCategory

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)

    admin =
      Brewery.Accounts.User
      |> Ash.Query.filter(email == "admin@brewery.test")
      |> Ash.read_one!(authorize?: false)
      |> Factory.signed_in()

    conn =
      add_session_cookie(
        conn,
        [value: %{"user_token" => admin.__metadata__.token}],
        BreweryWeb.Endpoint.session_options()
      )

    %{conn: conn}
  end

  defp category(name),
    do:
      IngredientCategory
      |> Ash.Query.filter(name == ^name)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

  # The middle of the first box that `selector` matches, in the viewport.
  defp middle(conn, selector) do
    {:ok, %{"x" => x, "y" => y}} =
      PlaywrightEx.Frame.evaluate(conn.frame_id,
        expression:
          "s => { const b = document.querySelector(s).getBoundingClientRect(); return {x: b.x + b.width / 2, y: b.y + b.height / 2}; }",
        is_function: true,
        arg: selector,
        timeout: 5000
      )

    {x, y}
  end

  # A drag of the pointer from the middle of `from` to the middle of `to`, in
  # steps, as a hand does it.
  defp pointer_drag(conn, from, to) do
    {x1, y1} = middle(conn, from)
    {x2, y2} = middle(conn, to)
    page = conn.page_id
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1, y: y1, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_down(page, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1 + 2, y: y1 + 2, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x2, y: y2, steps: 20, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_up(page, timeout: 5000)
    conn
  end

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  test "a category dragged onto another one by the pointer goes inside it", %{conn: conn} do
    hops = category("Hops")
    adjuncts = category("Adjuncts")

    row = fn c -> "[role=treegrid] [data-part~=item][data-id='#{c.id}'] > [data-part~=row]" end
    inside = "[data-id='#{hops.id}'] [data-part~=item][data-id='#{adjuncts.id}']"

    conn =
      conn
      |> visit("/ingredient-categories")
      |> assert_has(row.(adjuncts))
      |> refute_has(inside)
      |> pointer_drag(row.(adjuncts) <> " [data-part~=content]", row.(hops))
      |> assert_has(inside)

    eventually(fn ->
      IngredientCategory |> Ash.get!(adjuncts.id, authorize?: false) |> Map.get(:parent_id) ==
        hops.id
    end)

    conn
    |> reload_page()
    |> assert_has(inside)
  end
end
