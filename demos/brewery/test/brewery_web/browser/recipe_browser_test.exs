defmodule BreweryWeb.Browser.RecipeBrowserTest do
  @moduledoc """
  A recipe's ingredients and batches, and the import that updates
  ingredients, in headless Chromium over the demo data: the Ingredients
  tab of a recipe (a DataTable over `{recipe}.recipe_ingredients`), a
  batch's row that opens on its latest tests (a read in a row expansion,
  run when the row opens), and a CSV whose row names an ingredient that
  exists (`import_upsert`: it updates the stock, and creates the others).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, Ingredient, RecipeIngredient}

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

  test "a recipe's ingredients, in the order of the brew day", %{conn: conn} do
    [first | _] =
      RecipeIngredient
      |> Ash.Query.sort(:position)
      |> Ash.Query.load(:ingredient)
      |> Ash.read!(authorize?: false)
      |> Enum.group_by(& &1.recipe_id)
      |> Map.values()
      |> hd()

    conn
    |> visit("/recipes/#{first.recipe_id}?tab=ingredients")
    |> assert_has("[role=tab][aria-selected=true]", text: "Ingredients")
    |> assert_has("caption", text: "Ingredients of the recipe")
    |> assert_has("tbody tr[data-part~=row]:first-of-type", text: first.ingredient.name)
  end

  test "a batch's row opens on its latest tests, read when it opens", %{conn: conn} do
    batch =
      Batch
      |> Ash.Query.filter(test_count > 0)
      |> Ash.Query.sort(brew_date: :desc)
      |> Ash.Query.load(quality_tests: [:summary])
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    newest = Enum.max_by(batch.quality_tests, & &1.tested_at, DateTime)

    conn
    |> visit("/recipes/#{batch.recipe_id}?tab=batches")
    |> assert_has("tr[data-id='#{batch.id}']")
    |> refute_has("[data-part~=latest-tests]")
    |> click("tr[data-id='#{batch.id}'] button[data-part~=expand]")
    |> assert_has("tr[data-part~=expansion][data-for='#{batch.id}'] li", text: newest.summary)
    # The open row is in the URL (`?batch_table[open]=<id>`): a reload keeps it open.
    |> reload_page()
    |> assert_has("tr[data-part~=expansion][data-for='#{batch.id}'] li", text: newest.summary)
  end

  test "the open rows are in the URL: a reload, or a shared link, opens them", %{conn: conn} do
    batch =
      Batch
      |> Ash.Query.filter(test_count > 0)
      |> Ash.Query.sort(brew_date: :desc)
      |> Ash.Query.load(quality_tests: [:summary])
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    newest = Enum.max_by(batch.quality_tests, & &1.tested_at, DateTime)

    conn
    |> visit("/recipes/#{batch.recipe_id}?tab=batches&batch_table[open]=#{batch.id}")
    |> assert_has("tr[data-part~=expansion][data-for='#{batch.id}'] li", text: newest.summary)
    |> click("tr[data-id='#{batch.id}'] button[data-part~=expand]")
    |> refute_has("[data-part~=latest-tests]")
    |> assert_path("/recipes/#{batch.recipe_id}", query_params: %{"tab" => "batches"})
  end

  test "an import updates the ingredient of a row's name, and creates the others",
       %{conn: conn} do
    existing =
      Ingredient
      |> Ash.Query.sort(:name)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    path = Path.join(System.tmp_dir!(), "upsert-#{System.unique_integer([:positive])}.csv")
    File.write!(path, "name,stock_kg\n#{existing.name},77\nUpsert Hop,4\n")

    conn
    |> visit("/ingredients")
    |> click_button("Import CSV")
    |> within("dialog[open]", fn session ->
      session
      |> upload("CSV or Excel file", path)
      |> assert_has("[data-part='import-summary']", text: "2 of 2 rows can be imported")
      |> check("Update existing records")
      |> click_button("Import 2 rows")
    end)
    |> assert_has(".pyro-toast", text: "2 records imported")

    updated = Ash.get!(Ingredient, existing.id, authorize?: false)
    assert Decimal.equal?(updated.stock_kg, 77)
    assert updated.kind == existing.kind

    assert [_] =
             Ingredient
             |> Ash.Query.filter(name == ^existing.name)
             |> Ash.read!(authorize?: false)

    assert Ingredient
           |> Ash.Query.filter(name == "Upsert Hop")
           |> Ash.read_one!(authorize?: false)
  end

  test "without \"Update existing records\", an import only creates", %{conn: conn} do
    existing =
      Ingredient
      |> Ash.Query.sort(:name)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    path = Path.join(System.tmp_dir!(), "create-#{System.unique_integer([:positive])}.csv")
    File.write!(path, "name,stock_kg\n#{existing.name},77\nCreate Hop,4\n")

    conn
    |> visit("/ingredients")
    |> click_button("Import CSV")
    |> within("dialog[open]", fn session ->
      session
      |> upload("CSV or Excel file", path)
      |> assert_has("label", text: "Update existing records")
      |> refute_has("input[name=upsert]:checked")
      |> click_button("Import 2 rows")
    end)
    |> assert_has(".pyro-toast", text: "1 records imported")

    assert Ingredient
           |> Ash.Query.filter(name == "Create Hop")
           |> Ash.read_one!(authorize?: false)

    # The row of an existing name is not imported: the ingredient keeps its
    # stock, and there is still one of that name.
    assert Ash.get!(Ingredient, existing.id, authorize?: false).stock_kg == existing.stock_kg

    assert [_] =
             Ingredient
             |> Ash.Query.filter(name == ^existing.name)
             |> Ash.read!(authorize?: false)
  end
end
