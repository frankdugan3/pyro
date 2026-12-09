defmodule BreweryWeb.Browser.ListsBrowserTest do
  @moduledoc """
  The lists in headless Chromium, over the demo data (priv/repo/seeds.exs):
  the recipes' SortMenu with `:pm-bind` (the sort in the URL, `?s=-name`, and
  where the empty values go, `?s=++ibu`), the batches' search with named
  inputs, Brewed between (`{input.from}`, `{input.to}`), the batches'
  pages as links that the app's router follows (`page_href`), and the
  shipments' rows that open into their lines (`?table[open]=...`).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, Recipe}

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

    %{conn: conn, admin: admin}
  end

  test "the recipes: the sort menu sorts by name, down, kept in the URL and across a reload",
       %{conn: conn, admin: admin} do
    names =
      Recipe
      |> Ash.Query.sort(:name)
      |> Ash.read!(actor: admin)
      |> Enum.map(& &1.name)

    first = List.first(names)
    last = List.last(names)

    conn
    |> visit("/recipes")
    |> assert_has("h1", text: "Recipes")
    |> assert_has("tbody tr:first-child a", text: first, exact: true)
    |> click_button("[data-part~=trigger]", "Sort")
    |> click_button("[data-part~=add]", "Sort by")
    |> select("Sort by", option: "Name")
    |> click_button("Descending")
    |> assert_path("/recipes", query_params: %{"s" => "-name"})
    |> assert_has("tbody tr:first-child a", text: last, exact: true)
    |> reload_page()
    |> assert_path("/recipes", query_params: %{"s" => "-name"})
    |> assert_has("tbody tr:first-child a", text: last, exact: true)
  end

  test "the recipes: the sort menu puts the empty values first, in the URL and the read",
       %{conn: conn, admin: admin} do
    Factory.recipe(admin, %{name: "Unhopped #{System.unique_integer([:positive])}", ibu: nil})

    [first | _] =
      Recipe
      |> Ash.Query.sort(ibu: :asc_nils_first, name: :asc)
      |> Ash.read!(actor: admin)

    conn
    |> visit("/recipes")
    |> assert_has("h1", text: "Recipes")
    |> click_button("[data-part~=trigger]", "Sort")
    |> click_button("[data-part~=add]", "Sort by")
    |> select("Sort by", option: "Ibu")
    # The label is "Empty values", and "of Ibu" for a screen reader.
    |> select("select[data-part~=nils]", "Empty values of Ibu", option: "First", exact: false)
    |> assert_path("/recipes", query_params: %{"s" => "++ibu"})
    |> assert_has("tbody tr:first-child a", text: first.name, exact: true)
  end

  test "the shipments: a row opens into its lines, and stays open across a reload",
       %{conn: conn, admin: admin} do
    shipment =
      Brewery.Production.Shipment
      |> Ash.Query.sort(number: :desc)
      |> Ash.Query.load(:lines)
      |> Ash.read!(actor: admin, page: [limit: 25])
      |> Map.fetch!(:results)
      |> Enum.find(&(&1.lines != []))

    [line | _] = shipment.lines
    lines = "tr[data-part~=expansion][data-for='#{shipment.id}'] li[data-line='#{line.id}']"

    conn
    |> visit("/shipments")
    |> assert_has("h1", text: "Shipments")
    |> refute_has(lines)
    |> click("tr[data-id='#{shipment.id}'] button[data-part~=expand]")
    |> assert_has(lines, text: line.description)
    |> assert_path("/shipments", query_params: %{"table" => %{"open" => shipment.id}})
    |> reload_page()
    |> assert_has(lines, text: line.description)
  end

  test "the batches: a page of the pagination is a link, which the app's router follows",
       %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> assert_has("nav a[rel=next][href*='pager=2']")
    # A page load would lose this.
    |> evaluate("window.pyroKept = true")
    |> click("nav a[rel=next]")
    |> assert_path("/batches", query_params: %{"pager" => "2"})
    |> evaluate("window.pyroKept === true", &assert(&1 == true))
    |> assert_has("nav a[rel=prev][href*='pager=1']")
  end

  test "the batches: Brewed between filters once both dates are set", %{conn: conn, admin: admin} do
    [oldest | _] =
      Batch
      |> Ash.Query.sort(:brew_date)
      |> Ash.read!(actor: admin, page: [limit: 1])
      |> Map.fetch!(:results)

    day = Date.to_iso8601(oldest.brew_date)

    # A batch on the first page (the highest numbers first) brewed on
    # another day. (The oldest batch, B-2026-040, is also the first row.)
    other =
      Batch
      |> Ash.Query.sort(batch_number: :desc)
      |> Ash.read!(actor: admin, page: [limit: 5])
      |> Map.fetch!(:results)
      |> Enum.find(&(&1.brew_date != oldest.brew_date))

    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> assert_has("a", text: other.batch_number, exact: true)
    |> fill_in("Brewed between: To", with: day)
    # One date is not a search yet: the list stays whole (as a search, "to"
    # alone would hide the other batch).
    |> assert_path("/batches", query_params: %{"f" => %{"q" => %{"brewed" => %{"to" => day}}}})
    |> assert_has("a", text: other.batch_number, exact: true)
    |> fill_in("Brewed between: From", with: day)
    |> assert_path("/batches",
      query_params: %{"f" => %{"q" => %{"brewed" => %{"from" => day, "to" => day}}}}
    )
    |> assert_has("a", text: oldest.batch_number, exact: true)
    |> refute_has("a", text: other.batch_number, exact: true)
  end
end

defmodule BreweryWeb.Browser.PhoneMenuBrowserTest do
  @moduledoc """
  BreweryWeb.Shell on a phone: the menu button opens the menu in a drawer
  (`:pm-navigation` keeps AppShell's `menu_open`), and a link of the menu
  opens its page and closes the drawer.

      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case,
    async: false,
    browser_context_opts: [viewport: %{width: 390, height: 800}]

  import ExUnit.CaptureIO

  alias Brewery.Factory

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

  test "the menu button opens the menu, and a link of it closes it", %{conn: conn} do
    conn
    |> visit("/today")
    |> assert_has("h1", text: "Today")
    |> refute_has("dialog[open]")
    |> click_button("Open the menu")
    |> assert_has("dialog[open]", text: "Recipes")
    |> click_link("dialog[open] a", "Recipes", exact: true)
    |> assert_path("/recipes")
    |> assert_has("h1", text: "Recipes")
    |> refute_has("dialog[open]")
  end
end
