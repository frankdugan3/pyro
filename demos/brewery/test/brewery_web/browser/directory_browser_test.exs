defmodule BreweryWeb.Browser.DirectoryBrowserTest do
  @moduledoc """
  The people and the companies of the brewery in headless Chromium, over
  the demo data: the suppliers (a supplier as a modal, with its
  ingredients, and a delivery received there: the ingredient's `receive`),
  a delivery received from the ingredients' row menu, the customers (a
  customer with its shipments), and the team (a member with the batches
  they brewed, one who left, and Deactivate, which asks first).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Customer, Ingredient, Shipment, Staff, Supplier}

  require Ash.Query

  @moduletag :playwright

  @modal ".pyro-dialog dialog[open]"
  @open_menu "[role=menu]:popover-open"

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

  defp by_name(resource, name),
    do: resource |> Ash.Query.filter(name == ^name) |> Ash.read_one!(authorize?: false)

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  describe "the suppliers" do
    test "a supplier opens as a modal with its ingredients, and receives a delivery",
         %{conn: conn} do
      malt = by_name(Supplier, "Malt Masters")
      pilsner = by_name(Ingredient, "Pilsner malt")

      conn
      |> visit("/suppliers")
      |> assert_has("h1", text: "Suppliers")
      |> click_link("a", "Malt Masters")
      |> assert_has("#{@modal} h1", text: "Malt Masters")
      |> assert_has(@modal, text: "Delivers on Tuesdays.")
      |> assert_has("#{@modal} tr[data-id='#{pilsner.id}']", text: "Pilsner malt")
      |> click_button("#{@modal} tr[data-id='#{pilsner.id}'] button", "Receive")
      |> within("#{@modal}:has(h2:text-is('Receive'))", fn dialog ->
        dialog
        |> assert_has("h2", text: "Receive")
        |> fill_in("Quantity kg", with: "250", exact: false)
        |> fill_in("Lot number", with: "L7001", exact: false)
        |> click_button("Save")
      end)
      |> assert_has("#{@modal} tr[data-id='#{pilsner.id}']", text: "L7001")

      eventually(fn -> Decimal.equal?(by_name(Ingredient, "Pilsner malt").stock_kg, 1070) end)
      assert by_name(Ingredient, "Pilsner malt").lot_number == "L7001"
      assert malt.id == pilsner.supplier_id
    end

    test "the active ones, by the quick search; an inactive one is marked", %{conn: conn} do
      conn
      |> visit("/suppliers")
      |> assert_has("a", text: "Old Mill Malting")
      |> click_button("[role=search] button", "Active")
      |> refute_has("a", text: "Old Mill Malting")
      |> assert_has("a", text: "Malt Masters")
      |> visit("/suppliers/#{by_name(Supplier, "Old Mill Malting").id}")
      |> assert_has("h1", text: "Old Mill Malting")
      |> assert_has(".pyro-badge", text: "Inactive")
      |> assert_has(".pyro-empty-state, [data-part~=empty]")
    end

    test "New supplier (N) creates a supplier", %{conn: conn} do
      conn
      |> visit("/suppliers")
      |> assert_has("h1", text: "Suppliers")
      |> press("body", "n")
      |> within(@modal, fn dialog ->
        dialog
        |> assert_has("h2", text: "New supplier")
        |> fill_in("Name", with: "Bavarian Hops", exact: false)
        |> fill_in("Code", with: "BAVH", exact: false)
        |> click_button("Save")
      end)
      |> assert_has("a", text: "Bavarian Hops")

      eventually(fn -> by_name(Supplier, "Bavarian Hops") != nil end)
    end

    test "a supplier's Card shows its fields, and Edit changes them in place", %{conn: conn} do
      malt = by_name(Supplier, "Malt Masters")

      conn
      |> visit("/suppliers/#{malt.id}")
      |> assert_has("h1", text: "Malt Masters")
      # View mode: the values with their labels, and Edit.
      |> assert_has("dt", text: "Phone")
      |> refute_has("label", text: "Phone")
      |> click_button("Edit")
      |> fill_in("Phone", with: "+49 89 1234", exact: false)
      |> click_button("form button[type=submit]", "Save")
      # Saved, the Card is in view mode again, with the new value.
      |> assert_has("button", text: "Edit")
      |> assert_has("dd", text: "+49 89 1234")

      eventually(fn -> by_name(Supplier, "Malt Masters").phone == "+49 89 1234" end)
    end
  end

  test "the ingredients: a row's Receive a delivery adds to the stock", %{conn: conn} do
    mosaic = by_name(Ingredient, "Mosaic")

    conn
    |> visit("/ingredients")
    |> click("tr[data-id='#{mosaic.id}'] button[aria-label='Actions for Mosaic']")
    |> click("#{@open_menu} [role=menuitem]", "Receive a delivery")
    |> within(@modal, fn dialog ->
      dialog
      |> fill_in("Quantity kg", with: "10", exact: false)
      |> click_button("Save")
    end)
    |> refute_has(@modal)

    eventually(fn ->
      Decimal.equal?(by_name(Ingredient, "Mosaic").stock_kg, Decimal.add(mosaic.stock_kg, 10))
    end)
  end

  test "a customer opens with its latest shipments, each a link", %{conn: conn} do
    shipment =
      Shipment
      |> Ash.Query.sort(ship_date: :desc)
      |> Ash.Query.load(:customer)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    customer = Ash.load!(shipment.customer, :shipment_count, authorize?: false)

    conn
    |> visit("/customers")
    |> click_link("a", customer.name)
    |> assert_has("#{@modal} h1", text: customer.name)
    |> assert_has("#{@modal} a", text: "All #{customer.shipment_count} shipments")
    |> click_link("#{@modal} a", shipment.number)
    |> assert_path("/shipments/#{shipment.id}")
    |> assert_has("h1", text: shipment.number)
    # The shipment's customer opens as a modal over it.
    |> click_link("header a", customer.name)
    |> assert_has("#{@modal} h1", text: customer.name)

    assert by_name(Customer, customer.name).id == customer.id
  end

  describe "the team" do
    test "a member with the batches they brewed", %{conn: conn} do
      ana = by_name(Staff, "Ana Brewer") |> Ash.load!(:batch_count, authorize?: false)
      assert ana.batch_count > 0

      conn
      |> visit("/staff")
      |> click_link("a", "Ana Brewer")
      |> assert_has("#{@modal} h1", text: "Ana Brewer")
      |> assert_has("#{@modal} .pyro-badge", text: "Brewer")
      |> assert_has("#{@modal} caption", text: "Batches brewed")
      |> assert_has("#{@modal} tbody tr")
    end

    test "one who left has no batches, and Deactivate asks first", %{conn: conn} do
      tom = by_name(Staff, "Tom Becker")
      ben = by_name(Staff, "Ben Kowalski")

      conn
      |> visit("/staff/#{tom.id}")
      |> assert_has("h1", text: "Tom Becker")
      |> assert_has(".pyro-badge", text: "Left")
      |> assert_has(".pyro-empty-state", text: "No batches yet")
      |> refute_has("button", text: "Deactivate")
      |> visit("/staff")
      |> click("tr[data-id='#{ben.id}'] button[aria-label='Actions for Ben Kowalski']")
      |> click("#{@open_menu} [role=menuitem]", "Deactivate")
      |> assert_has("[role=alertdialog]",
        text: "Deactivate this member? They brew no new batches."
      )
      |> click_button("Confirm")

      eventually(fn -> by_name(Staff, "Ben Kowalski").active == false end)
    end
  end
end
