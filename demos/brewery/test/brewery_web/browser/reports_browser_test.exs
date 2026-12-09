defmodule BreweryWeb.Browser.ReportsBrowserTest do
  @moduledoc """
  The links and the groups of the charts of Reports in headless Chromium,
  over the demo data: a stacked bar (a recipe) and its segments (a recipe
  in a stage) open the batches they count, a slice of the carrier donut
  opens the shipments of its carrier, and the failed tests by kind show
  every kind, a kind without failures at 0 (`empty="show"`).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, QualityTest, Recipe, Shipment}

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

  @stacked ".pyro-stacked-bar-chart"

  defp hazy,
    do: Recipe |> Ash.Query.filter(name == "Hazy Daze") |> Ash.read_one!(authorize?: false)

  defp batch_of(recipe, stage) do
    Batch
    |> Ash.Query.filter(recipe_id == ^recipe.id and stage == ^stage)
    |> Ash.Query.sort(batch_number: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read_one!(authorize?: false)
  end

  test "a stacked bar opens the batches of its recipe", %{conn: conn} do
    recipe = hazy()

    other =
      Batch
      |> Ash.Query.filter(recipe_id != ^recipe.id)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/reports")
    |> click_link("#{@stacked} tr[data-id='#{recipe.id}'] [data-part~='link']", "Hazy Daze")
    |> assert_path("/batches", query_params: %{"f" => %{"recipe_id" => recipe.id}})
    |> assert_has("a", text: batch_of(recipe, :complete).batch_number, exact: true)
    |> refute_has("a", text: other.batch_number, exact: true)
  end

  test "a segment of a stacked bar opens the batches of its recipe and stage", %{conn: conn} do
    recipe = hazy()
    complete = batch_of(recipe, :complete)

    conn
    |> visit("/reports")
    |> click(
      "#{@stacked} tr[data-id='#{recipe.id}'] a[data-part~='segment-link'][href*='complete']"
    )
    |> assert_path("/batches",
      query_params: %{"f" => %{"recipe_id" => recipe.id, "stage" => "complete"}}
    )
    |> assert_has("a", text: complete.batch_number, exact: true)
  end

  test "a slice of the carrier donut opens the shipments of its carrier", %{conn: conn} do
    courier =
      Shipment
      |> Ash.Query.filter(carrier == :courier)
      |> Ash.Query.sort(number: :desc)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    truck =
      Shipment
      |> Ash.Query.filter(carrier == :truck)
      |> Ash.Query.sort(number: :desc)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/reports")
    |> click(".pyro-donut-chart [data-part~='link']", "Courier")
    |> assert_path("/shipments", query_params: %{"f" => %{"carrier" => "courier"}})
    |> assert_has("a", text: courier.number, exact: true)
    |> refute_has("a", text: truck.number, exact: true)
  end

  test "the failed tests by kind show every kind, without failures at 0", %{conn: conn} do
    failed =
      QualityTest
      |> Ash.Query.filter(passed == false)
      |> Ash.read!(authorize?: false)
      |> Enum.frequencies_by(& &1.kind)

    none = Enum.find([:gravity, :ph, :abv, :sensory, :micro], &(not Map.has_key?(failed, &1)))
    assert none, "every kind has a failure in the seed"

    chart = ".pyro-bar-chart:has(caption:text('Failed tests by kind'))"

    conn
    |> visit("/reports")
    |> assert_has("#{chart} caption", text: "Failed tests by kind")
    |> assert_has("#{chart} tr[data-part~='row']", count: 5)
    |> assert_has("#{chart} tr[data-id='#{none}']", text: "0")
    |> assert_has("#{chart} tr[data-id='ph']", text: "#{failed[:ph]}")
  end
end
