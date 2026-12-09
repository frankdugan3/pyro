defmodule BreweryWeb.Browser.FormsBrowserTest do
  @moduledoc """
  The forms of step 4 in headless Chromium, over the demo data: a form in
  steps (in a dialog, and on a page with its own Save), a managed
  argument's rows (`:pm-each-input`), an input shown by the parent's value, and a
  clone.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, Recipe, Shipment}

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

  # The browser saves on its own time: the record shows up soon.
  defp eventually(fun, tries \\ 50) do
    case fun.() do
      result when result not in [nil, false] -> result
      _ when tries == 0 -> flunk("the record did not change")
      _ -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  defp one(query), do: Ash.read_one!(query, authorize?: false)

  defp line(n), do: ":nth-match([data-line], #{n})"

  test "New recipe: a form in steps checks each step, then creates the recipe", %{conn: conn} do
    conn
    |> visit("/recipes")
    |> click_button("New recipe")
    |> within("dialog[open]", fn dialog ->
      dialog
      |> assert_has("[aria-current=step]", text: "The beer")
      # Next with an empty name stays on the step and shows its error.
      |> click_button("Next")
      |> assert_has("[aria-current=step]", text: "The beer")
      |> assert_has(".pyro-text-input", text: "is required")
      |> fill_in("Name", with: "Step Ale", exact: false)
      |> click_button("Next")
      |> assert_has("[aria-current=step]", text: "The targets")
      |> fill_in("OG", with: "1.050", exact: false)
      |> click_button("Next")
      |> assert_has("[aria-current=step]", text: "Tasting")
      |> click_button("Next")
      |> assert_has("[aria-current=step]", text: "Review")
      |> assert_has("dd", text: "Step Ale")
      |> click_button("Save")
    end)

    recipe = eventually(fn -> Recipe |> Ash.Query.filter(name == "Step Ale") |> one() end)
    assert Decimal.equal?(recipe.target_og, Decimal.new("1.050"))
  end

  test "New recipe page: the template's own Save shows on the last step only", %{conn: conn} do
    conn
    |> visit("/recipes/new")
    |> assert_has("[aria-current=step]", text: "The beer")
    |> refute_has("button", text: "Save the recipe")
    |> fill_in("Name", with: "Page Step Ale", exact: false)
    |> click_button("Next")
    |> assert_has("[aria-current=step]", text: "The targets")
    |> refute_has("button", text: "Save the recipe")
    |> click_button("Next")
    |> click_button("Next")
    |> assert_has("[aria-current=step]", text: "Review")
    |> click_button("Save the recipe")

    eventually(fn -> Recipe |> Ash.Query.filter(name == "Page Step Ale") |> one() end)
  end

  test "New batch: the brewer's options are the active staff (`:pm-options` on the Combobox)", %{
    conn: conn
  } do
    admin =
      Brewery.Accounts.User
      |> Ash.Query.filter(email == "admin@brewery.test")
      |> Ash.read_one!(authorize?: false)

    Ash.create!(
      Brewery.Production.Staff,
      %{name: "Rita Retired", email: "rita.retired@brewery.test", role: :brewer, active: false},
      actor: admin
    )

    conn
    |> visit("/batches")
    |> click_button("New batch")
    |> within("dialog[open]", fn dialog ->
      dialog
      |> fill_in("Brewer", with: "Ri", exact: false)
      |> refute_has("[role=option]", text: "Rita Retired")
      |> fill_in("Brewer", with: "Ana", exact: false)
      |> assert_has("[role=option]", text: "Ana Brewer")
    end)
  end

  test "New shipment: two lines, one removed; a pickup has no cases", %{conn: conn} do
    batch = Batch |> Ash.Query.limit(1) |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/shipments/new")
    |> fill_in("Number", with: "S-T-001", exact: false)
    |> fill_in("Customer", with: "Coastal", exact: false)
    |> click("[role=option]", "Coastal Beverage")
    |> click_button("Add a line")
    |> click_button("Add a line")
    |> within(line(1), fn row ->
      row
      |> fill_in("Description", with: "Kept", exact: false)
      |> fill_in("Kegs", with: "3", exact: false)
      |> fill_in("Batch", with: batch.batch_number, exact: false)
      |> click("[role=option]", batch.batch_number)
      |> assert_has("label", text: "Cases")
    end)
    |> within(line(2), fn row ->
      row
      |> fill_in("Description", with: "Removed", exact: false)
      |> click_button("Remove the line")
    end)
    |> refute_has(line(2))
    |> choose("Pickup")
    |> within(line(1), &refute_has(&1, "label", text: "Cases"))
    |> click_button("Create the shipment")

    shipment =
      eventually(fn ->
        Shipment
        |> Ash.Query.filter(number == "S-T-001")
        |> Ash.Query.load(:lines)
        |> Ash.read_one!(authorize?: false)
      end)

    assert shipment.carrier == :pickup
    assert [%{description: "Kept", kegs: 3, batch_id: batch_id}] = shipment.lines
    assert batch_id == batch.id
  end

  test "Shipment: a line links to its batch, which opens over the shipment", %{conn: conn} do
    shipment =
      Shipment
      |> Ash.Query.load(lines: :batch)
      |> Ash.read!(authorize?: false)
      |> Enum.find(fn s -> Enum.any?(s.lines, & &1.batch) end)

    line = Enum.find(shipment.lines, & &1.batch)

    conn
    |> visit("/shipments/#{shipment.id}")
    |> click_link("form[data-line='#{line.id}'] a", line.batch.batch_number)
    |> assert_has("dialog[open] h1", text: line.batch.batch_number)
  end

  test "Clone: a batch's values open New batch, which creates another", %{conn: conn} do
    batch =
      Batch
      |> Ash.Query.sort(batch_number: :desc)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/batches?f[q][by_number]=#{batch.batch_number}")
    |> click("tr[data-id='#{batch.id}'] button[aria-label='Actions for #{batch.batch_number}']")
    |> click("[role=menu]:popover-open [role=menuitem]", "Clone")
    |> within("dialog[open]", fn dialog ->
      dialog
      |> assert_has("input", value: batch.batch_number)
      |> fill_in("Batch number", with: "B-T-CLONE", exact: false)
      |> click_button("Save")
    end)

    clone = eventually(fn -> Batch |> Ash.Query.filter(batch_number == "B-T-CLONE") |> one() end)
    assert clone.id != batch.id
    assert clone.recipe_id == batch.recipe_id
  end
end
