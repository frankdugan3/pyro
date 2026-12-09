defmodule BreweryWeb.Browser.RecipeActionsBrowserTest do
  @moduledoc """
  The recipes in headless Chromium, over the demo data: a recipe's
  ingredients put in the order of the brew day by their handles (the flat
  `PyroManiac.Ordering` of the recipe's lines, `:on-move` on the
  DataTable), the tasting notes' empty state, Retire, which asks first only
  for a recipe with batches (a `:pm-confirm` expression), and the selected
  recipes retired together (the bulk `retire`).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Recipe, RecipeIngredient}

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

  defp recipe(name),
    do: Recipe |> Ash.Query.filter(name == ^name) |> Ash.read_one!(authorize?: false)

  defp lines(recipe) do
    RecipeIngredient
    |> Ash.Query.filter(recipe_id == ^recipe.id)
    |> Ash.Query.sort(:position)
    |> Ash.Query.load(:ingredient)
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.ingredient.name)
  end

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  @row "tbody tr[data-part~=row]"

  test "an ingredient moved down by its handle keeps its place after a reload", %{conn: conn} do
    hazy = recipe("Hazy Daze")
    assert ["Pale ale malt", "Flaked oats" | _] = lines(hazy)
    handle = "#{@row} button[aria-label^='Move Pale ale malt']"

    conn =
      conn
      |> visit("/recipes/#{hazy.id}?tab=ingredients")
      |> assert_has("#{@row}:first-of-type", text: "Pale ale malt")
      |> press(handle, " ")
      |> press(handle, "ArrowDown")
      |> press(handle, " ")
      |> assert_has("#{@row}:first-of-type", text: "Flaked oats")

    eventually(fn -> match?(["Flaked oats", "Pale ale malt" | _], lines(hazy)) end)

    conn
    |> reload_page()
    |> assert_has("#{@row}:first-of-type", text: "Flaked oats")
    |> assert_has("#{@row}:nth-of-type(2)", text: "Pale ale malt")
  end

  test "a recipe without tasting notes says so", %{conn: conn, admin: admin} do
    fresh = Factory.recipe(admin, %{name: "Untasted Amber"})

    conn
    |> visit("/recipes/#{fresh.id}?tab=tasting")
    |> assert_has("[role=tab][aria-selected=true]", text: "Tasting")
    |> assert_has(".pyro-empty-state", text: "No tasting notes yet")
    |> visit("/recipes/#{recipe("Hazy Daze").id}?tab=tasting")
    |> refute_has(".pyro-empty-state")
  end

  describe "Retire" do
    test "asks first for a recipe with batches", %{conn: conn} do
      hazy = recipe("Hazy Daze") |> Ash.load!(:batch_count, authorize?: false)
      assert hazy.batch_count > 0

      conn
      |> visit("/recipes/#{hazy.id}")
      |> click_button("Retire")
      |> assert_has("[role=alertdialog]",
        text: "The recipe has batches. Retire it? The batches stay."
      )
      |> click_button("Confirm")
      |> assert_has("li[aria-current='step']", text: "Retired")

      eventually(fn -> recipe("Hazy Daze").status == :retired end)
    end

    test "retires a recipe without batches at once", %{conn: conn, admin: admin} do
      fresh = Factory.recipe(admin, %{name: "Short Lived"})
      Ash.update!(fresh, %{}, action: :activate, actor: admin)

      conn
      |> visit("/recipes/#{fresh.id}")
      |> assert_has("li[aria-current='step']", text: "Active")
      |> click_button("Retire")
      |> refute_has("[role=alertdialog]")
      |> assert_has("li[aria-current='step']", text: "Retired")

      eventually(fn -> recipe("Short Lived").status == :retired end)
    end
  end

  test "the selected recipes are retired together", %{conn: conn} do
    conn
    |> visit("/recipes")
    |> assert_has("a", text: "Copper Kettle")
    |> refute_has("[role=toolbar][aria-label='Selected recipes']")
    |> check("Select Copper Kettle")
    |> check("Select Farmhouse Lane")
    |> within("[role=toolbar][aria-label='Selected recipes']", &click_button(&1, "Retire"))
    |> assert_has("[role=alertdialog]", text: "Retire the selected recipes? Their batches stay.")
    |> click_button("Confirm")

    eventually(fn ->
      recipe("Copper Kettle").status == :retired and recipe("Farmhouse Lane").status == :retired
    end)

    assert recipe("Hazy Daze").status == :active
  end
end
