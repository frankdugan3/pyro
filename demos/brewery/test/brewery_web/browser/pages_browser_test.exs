defmodule BreweryWeb.Browser.PagesBrowserTest do
  @moduledoc """
  The pages of BreweryWeb.UI in headless Chromium, over the demo data
  (priv/repo/seeds.exs, in the sandbox of the test): Today, the batches, a
  batch through its link, and its recipe through its link; the list of the
  batches: a search, a sort, a page and the columns, which a reload keeps.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.Batch

  require Ash.Query

  # Not `:browser`: the Case reads that tag as the browser to launch.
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

    %{conn: conn, admin: admin}
  end

  test "Today, the batches, a batch and its recipe", %{conn: conn, admin: admin} do
    # The first of "In production" on Today: the oldest brew in a tank.
    [brewing | _] =
      Batch
      |> Ash.Query.filter(stage in [:brewing, :fermenting, :conditioning, :packaging])
      |> Ash.Query.sort(:brew_date)
      |> Ash.read!(actor: admin, page: [limit: 1])
      |> Map.fetch!(:results)

    [newest | _] =
      Batch
      |> Ash.Query.sort(batch_number: :desc)
      |> Ash.Query.load(:recipe)
      |> Ash.read!(actor: admin, page: [limit: 1])
      |> Map.fetch!(:results)

    conn
    |> visit("/today")
    |> assert_has("h1", text: "Today")
    |> assert_has("h2", text: "Late")
    |> assert_has("h2", text: "In production")
    |> assert_has("a", text: brewing.batch_number, exact: true)
    |> click_link("a[data-part~='link']", "Batches", exact: true)
    |> assert_has("h1", text: "Batches")
    # The batch opens as a modal over the batches, and its recipe over it.
    |> click_link(newest.batch_number)
    |> assert_has(".pyro-dialog dialog[open] h1", text: newest.batch_number)
    |> assert_has("[role=tab][aria-selected=true]", text: "Quality")
    |> click_link(".pyro-dialog dialog[open] [data-part~=meta] a", newest.recipe.name)
    |> assert_has(".pyro-dialog dialog[open] h1", text: newest.recipe.name)
    |> assert_has(".pyro-dialog dialog[open] caption", text: "Batches of the recipe")
  end

  # BreweryWeb.Shell: the account menu of `actor`, and Sign out, a
  # route of the server that the app's router does not take.
  test "the account menu: the user, the role, and Sign out", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button("Account: Alex Admin")
    |> assert_has("[role=dialog]:popover-open [data-part~=detail]", text: "Role: Admin")
    |> click_link("[role=dialog]:popover-open a", "Sign out")
    # A full load of the server's route (AshAuthentication's sign-out
    # page), not a page of the app's router: the shell is gone.
    |> assert_path("/sign-out")
    |> refute_has(".pyro-shell")
  end

  # The seeds have 40 batches, B-2026-001 to B-2026-040.
  test "the batches: a search, a sort by a header, page 2 and the columns, kept across a reload",
       %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      # The newest batch first; the optional columns start hidden.
      |> assert_has("a", text: "B-2026-040", exact: true)
      |> assert_has("th[data-part=th]", text: "Brew day")
      |> refute_has("th[data-part=th]", text: "Notes")
      |> fill_in("Batch number", with: "B-2026-0")
      |> assert_path("/batches", query_params: %{"f" => %{"q" => %{"by_number" => "B-2026-0"}}})
      |> click("button[data-part='sort'][data-column='batch_number']")
      |> assert_has("a", text: "B-2026-001", exact: true)
      |> refute_has("a", text: "B-2026-040", exact: true)
      # A page is a link (`page_href`), which the app's router follows.
      |> click("nav a[rel=next]")
      |> assert_has("a", text: "B-2026-040", exact: true)
      |> refute_has("a", text: "B-2026-001", exact: true)
      |> click_button("Columns")
      |> uncheck("Volume")
      |> check("Notes")
      |> refute_has("th[data-part=th]", text: "Volume")
      |> assert_has("th[data-part=th]", text: "Notes")

    params = %{
      "f" => %{"q" => %{"by_number" => "B-2026-0"}},
      "table" => %{"sort" => "batch_number"},
      "pager" => "2"
    }

    conn
    |> assert_path("/batches", query_params: params)
    |> reload_page()
    |> assert_path("/batches", query_params: params)
    |> assert_has("a", text: "B-2026-040", exact: true)
    |> refute_has("a", text: "B-2026-001", exact: true)
    |> assert_has("input[type=search]", value: "B-2026-0")
    |> assert_has("th[aria-sort='ascending']", text: "Batch")
    |> refute_has("th[data-part=th]", text: "Volume")
    |> assert_has("th[data-part=th]", text: "Notes")
    # A narrower search goes back to page 1.
    |> fill_in("Batch number", with: "B-2026-00")
    |> assert_has("a", text: "B-2026-001", exact: true)
    |> refute_has("a", text: "B-2026-010", exact: true)
    |> assert_path("/batches",
      query_params: %{
        "f" => %{"q" => %{"by_number" => "B-2026-00"}},
        "table" => %{"sort" => "batch_number"}
      }
    )
  end
end
