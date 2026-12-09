defmodule BreweryWeb.Browser.LayersBrowserTest do
  @moduledoc """
  The record views and the layers (`:pm-to ... :pm-open-in`, `:pm-bind`, related reads)
  in headless Chromium, over the demo data: a batch opened as a modal from
  the batches, a recipe stacked on it, closed back, and kept by a reload;
  Previous and Next in the list; the comments in a drawer; a tab in the
  URL; and a related list's link that sets the filter of its page.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, QualityTest}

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

  defp batch(number) do
    Batch
    |> Ash.Query.filter(batch_number == ^number)
    |> Ash.Query.load(:recipe)
    |> Ash.read_one!(authorize?: false)
  end

  # The batches of the list, which Previous and Next go through.
  defp batches, do: Ash.count!(Batch, authorize?: false)

  # The `layer` params of the URL, once they are `expected` (the URL
  # changes on the browser's own time).
  defp assert_layers(conn, expected, tries \\ 50) do
    evaluate(conn, "new URLSearchParams(window.location.search).getAll('layer')", fn layers ->
      cond do
        layers == expected ->
          :ok

        tries == 0 ->
          assert layers == expected

        true ->
          Process.sleep(100)
          assert_layers(conn, expected, tries - 1)
      end
    end)
  end

  @modal ".pyro-dialog dialog[open]"
  @drawer ".pyro-drawer dialog[open]"

  test "a batch as a modal over the batches, a recipe stacked on it, a reload, and back",
       %{conn: conn} do
    b = batch("B-2026-040")
    from = "0:BreweryWeb.BatchesPage:batches"

    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_link("B-2026-040")
    |> assert_has("#{@modal} h1", text: "B-2026-040")
    |> assert_has("h1", text: "Batches")
    |> assert_layers(["/batches/#{b.id}~modal~#{from}"])
    # Previous and Next in the table's order: the newest first.
    |> assert_has("#{@modal} [data-part=record-position]", text: "1 of #{batches()}")
    |> click("#{@modal} button[aria-label='Next record']")
    |> assert_has("#{@modal} h1", text: "B-2026-039")
    |> assert_has("#{@modal} [data-part=record-position]", text: "2 of #{batches()}")
    |> click("#{@modal} button[aria-label='Previous record']")
    |> assert_has("#{@modal} h1", text: "B-2026-040")
    # The recipe of the batch, stacked on it.
    |> click_link("#{@modal} [data-part~=meta] a", b.recipe.name)
    |> assert_has("#{@modal} h1", text: b.recipe.name)
    |> assert_layers(["/batches/#{b.id}~modal~#{from}", "/recipes/#{b.recipe_id}~modal"])
    # A reload keeps the stack.
    |> reload_page()
    |> assert_has("#{@modal} h1", text: b.recipe.name)
    |> assert_has("#{@modal} h1", text: "B-2026-040")
    |> assert_has("h1", text: "Batches")
    # Escape closes the top layer; the batch stays.
    |> press(@modal <> " >> nth=1", "Escape")
    |> assert_layers(["/batches/#{b.id}~modal~#{from}"])
    |> refute_has("#{@modal} h1", text: b.recipe.name)
    |> assert_has("#{@modal} h1", text: "B-2026-040")
    |> click("#{@modal} button[aria-label='Close']")
    |> assert_layers([])
    |> refute_has(@modal)
    |> assert_path("/batches")
  end

  test "the comments of a batch in a drawer", %{conn: conn} do
    b = batch("B-2026-040")

    conn
    |> visit("/batches")
    |> assert_has("a", text: "B-2026-040", exact: true)
    |> click("tr[data-id='#{b.id}'] button[aria-label='Actions for B-2026-040']")
    |> click("[role=menu]:popover-open [role=menuitem]", "Comments")
    |> assert_has("#{@drawer} h1", text: "Comments on B-2026-040")
    # From a row: Previous and Next go through the batches.
    |> assert_layers(["/batches/#{b.id}/comments~drawer~0:BreweryWeb.BatchesPage:batches"])
  end

  test "a batch's tab is in the URL; its related tests link to their page with its filter",
       %{conn: conn} do
    tested =
      QualityTest
      |> Ash.Query.sort(tested_at: :desc)
      |> Ash.Query.load(:summary)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    b = Ash.get!(Batch, tested.batch_id, authorize?: false)

    tests =
      QualityTest
      |> Ash.Query.filter(batch_id == ^b.id)
      |> Ash.count!(authorize?: false)

    other =
      QualityTest
      |> Ash.Query.filter(batch_id != ^b.id)
      |> Ash.Query.load(:batch)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: b.batch_number)
    |> assert_has("[role=tab][aria-selected=true]", text: "Quality")
    |> assert_has("caption", text: "Quality tests")
    |> assert_has("td", text: tested.summary)
    |> click("[role=tab]", "Recipe")
    |> assert_path("/batches/#{b.id}", query_params: %{"tab" => "recipe"})
    |> refute_has("caption", text: "Quality tests")
    |> reload_page()
    |> assert_has("[role=tab][aria-selected=true]", text: "Recipe")
    |> click("[role=tab]", "Quality")
    |> assert_path("/batches/#{b.id}")
    |> click_link("All #{tests} tests")
    |> assert_has("h1", text: "Quality tests")
    |> assert_path("/quality-tests", query_params: %{"f" => %{"batch_id" => b.id}})
    |> assert_has("a", text: b.batch_number, exact: true)
    |> refute_has("a", text: other.batch.batch_number, exact: true)
  end
end
