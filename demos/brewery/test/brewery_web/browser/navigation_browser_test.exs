defmodule BreweryWeb.Browser.NavigationBrowserTest do
  @moduledoc """
  The navigation of the brewery in headless Chromium, over the demo data:
  the menu's groups (the production, the inventory, the sales and the
  team), which show only with an item that the user may open (the team is
  for the managers); the command palette's commands, which open a list
  already filtered; the unread count of Today and Mark all read of the
  notifications; and the app's shortcuts beyond N (G D, a batch's T and C,
  a recipe's R, a shipment's S and L, New shipment's Mod+Enter).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, Comment, Notification, Recipe, Shipment}

  require Ash.Query

  @moduletag :playwright

  @menu "[data-part=sidebar] nav[aria-label='Navigation']"
  @palette "dialog[open]"
  @modal ".pyro-dialog dialog[open]"
  @drawer ".pyro-drawer dialog[open]"

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    admin = seeded("admin@brewery.test")
    %{conn: sign_in(conn, admin), admin: admin}
  end

  defp seeded(email) do
    Brewery.Accounts.User
    |> Ash.Query.filter(email == ^email)
    |> Ash.read_one!(authorize?: false)
    |> Factory.signed_in()
  end

  defp sign_in(conn, user) do
    add_session_cookie(
      conn,
      [value: %{"user_token" => user.__metadata__.token}],
      BreweryWeb.Endpoint.session_options()
    )
  end

  defp unread(user) do
    Notification
    |> Ash.Query.for_read(:unread, %{}, actor: user)
    |> Ash.read!(actor: user, page: [limit: 250])
    |> Map.get(:results)
  end

  defp assert_eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the condition did not hold")
      true -> Process.sleep(100) && assert_eventually(fun, tries - 1)
    end
  end

  describe "the menu" do
    test "groups the pages by the work of the brewery", %{conn: conn} do
      conn
      |> visit("/batches")
      |> assert_has("#{@menu} summary[data-part~=group]", text: "Production")
      |> assert_has("#{@menu} summary[data-part~=group]", text: "Inventory")
      |> assert_has("#{@menu} summary[data-part~=group]", text: "Sales")
      |> assert_has("#{@menu} summary[data-part~=group]", text: "Team")
      |> assert_has("#{@menu} details[open]:has(a[aria-current=page])", text: "Production")
      |> click_link("#{@menu} a", "Suppliers")
      |> assert_path("/suppliers")
      |> assert_has("h1", text: "Suppliers")
      |> assert_has("#{@menu} details[open]:has(a[aria-current=page])", text: "Inventory")
      |> click_link("#{@menu} a", "Customers")
      |> assert_path("/customers")
      |> assert_has("h1", text: "Customers")
      |> assert_has("#{@menu} details[open]:has(a[aria-current=page])", text: "Sales")
      |> click_link("#{@menu} a", "Staff")
      |> assert_path("/staff")
      |> assert_has("h1", text: "Staff")
    end

    test "a closed group hides its items, and opens again", %{conn: conn} do
      conn
      |> visit("/batches")
      |> assert_has("#{@menu} a", text: "Customers")
      |> click("#{@menu} summary[data-part~=group]", "Sales")
      |> refute_has("#{@menu} a:visible", text: "Customers")
      |> click("#{@menu} summary[data-part~=group]", "Sales")
      |> assert_has("#{@menu} a:visible", text: "Customers")
    end

    test "a restricted role sees only what it may open: no team for a viewer", %{conn: conn} do
      conn
      |> sign_in(seeded("viewer@brewery.test"))
      |> visit("/batches")
      |> assert_has("#{@menu} a", text: "Customers")
      |> assert_has("#{@menu} summary[data-part~=group]", text: "Production")
      |> refute_has("#{@menu} a", text: "Staff")
      # The group of no visible item does not show.
      |> refute_has("#{@menu} summary[data-part~=group]", text: "Team")
      # Nor does the palette find the page.
      |> press("body", "Control+k")
      |> type("#{@palette} [role=combobox]", "staff")
      |> refute_has("#{@palette} [role=option]", text: "Staff")
    end

    test "a manager sees the team", %{conn: conn} do
      conn
      |> sign_in(seeded("manager@brewery.test"))
      |> visit("/batches")
      |> assert_has("#{@menu} summary[data-part~=group]", text: "Team")
      |> click_link("#{@menu} a", "Staff")
      |> assert_has("h1", text: "Staff")
      |> assert_has("a", text: "Ana Brewer")
    end
  end

  describe "the command palette" do
    test "Late batches opens the batches with the Late search on", %{conn: conn, admin: admin} do
      late =
        Factory.batch(admin, %{
          batch_number: "B-2026-997",
          brew_date: Date.add(Date.utc_today(), -30),
          package_date: Date.add(Date.utc_today(), -3)
        })

      on_time =
        Batch
        |> Ash.Query.filter(stage == :planned)
        |> Ash.Query.limit(1)
        |> Ash.read_one!(authorize?: false)

      conn
      |> visit("/today")
      |> assert_has("h1", text: "Today")
      |> press("body", "Control+k")
      |> type("#{@palette} [role=combobox]", "overdue")
      |> assert_has("#{@palette} [role=option][data-active]", text: "Late batches")
      |> press("#{@palette} [role=combobox]", "Enter")
      |> assert_path("/batches", query_params: %{"f" => %{"q" => %{"late" => ""}}})
      |> assert_has("button[aria-pressed=true]", text: "Late")
      |> assert_has("a", text: late.batch_number, exact: true)
      |> refute_has("a", text: on_time.batch_number, exact: true)
    end

    test "the commands are in their groups, and a command opens its page", %{conn: conn} do
      conn
      |> visit("/today")
      |> assert_has("h1", text: "Today")
      |> press("body", "Control+k")
      |> type("#{@palette} [role=combobox]", "approve")
      |> assert_has("#{@palette} [role=group]", text: "Sales")
      |> assert_has("#{@palette} [role=option][data-active]", text: "Shipments to approve")
      |> press("#{@palette} [role=combobox]", "Enter")
      |> assert_path("/shipments", query_params: %{"f" => %{"q" => %{"to_approve" => ""}}})
      |> assert_has("button[aria-pressed=true]", text: "To approve")
      |> press("body", "Control+k")
      |> type("#{@palette} [role=combobox]", "day plan")
      |> assert_has("#{@palette} [role=option][data-active]", text: "Day plan of the cellar")
      |> press("#{@palette} [role=combobox]", "Enter")
      |> assert_path("/cellar", query_params: %{"view" => "day_plan"})
      |> assert_has("[role=tab][aria-selected=true]", text: "Day plan")
    end
  end

  describe "the notifications" do
    # Alex mentions Ana in a comment on a batch.
    defp mention_ana(admin, ana) do
      batch =
        Batch |> Ash.Query.filter(batch_number == "B-2026-040") |> Ash.read_one!(actor: admin)

      Ash.create!(
        Comment,
        %{batch_id: batch.id, body: "Taste it today, @Ana Brewer.", mentions: [ana.id]},
        actor: admin
      )
    end

    defp today_count(n),
      do: "#{@menu} a:has-text('Today') [data-part='count'][title='#{n} unread']"

    test "Today counts the unread notifications", %{conn: conn, admin: admin} do
      ana = seeded("brewer@brewery.test")
      n = length(unread(ana))
      assert n > 0

      conn =
        conn
        |> sign_in(ana)
        |> visit("/batches")
        |> assert_has(today_count(n), text: "#{n}")

      mention_ana(admin, ana)

      conn
      |> reload_page()
      |> assert_has(today_count(n + 1), text: "#{n + 1}")
    end

    test "Today's count follows a new notification and Mark all read", %{
      conn: conn,
      admin: admin
    } do
      ana = seeded("brewer@brewery.test")
      n = length(unread(ana))

      conn =
        conn
        |> sign_in(ana)
        |> visit("/batches")
        |> assert_has(today_count(n), text: "#{n}")

      mention_ana(admin, ana)

      conn
      |> assert_has(today_count(n + 1), text: "#{n + 1}")
      |> click(".pyro-notifications [data-part~=trigger]")
      |> click_button(".pyro-notifications [data-part~=read-all]", "Mark all read")
      |> refute_has(".pyro-notifications [data-part~=count]")
      |> refute_has("#{@menu} a:has-text('Today') [data-part='count']")
    end

    test "Mark all read reads every notification", %{conn: conn} do
      ana = seeded("brewer@brewery.test")
      assert unread(ana) != []

      conn =
        conn
        |> sign_in(ana)
        |> visit("/batches")
        |> assert_has(".pyro-notifications [data-part~=count]")
        |> click(".pyro-notifications [data-part~=trigger]")
        |> click_button(".pyro-notifications [data-part~=read-all]", "Mark all read")
        |> refute_has(".pyro-notifications [data-part~=count]")

      assert_eventually(fn -> unread(ana) == [] end)

      conn
      |> reload_page()
      |> assert_has("h1", text: "Batches")
      |> refute_has(".pyro-notifications [data-part~=count]")
      |> refute_has("#{@menu} a:has-text('Today') [data-part='count']")
    end

    test "a mention on a shipment opens the shipment", %{conn: conn} do
      sam = seeded("sales@brewery.test")
      shipment = Shipment |> Ash.Query.filter(number == "S-2026-011") |> Ash.read_one!(actor: sam)

      conn
      |> sign_in(sam)
      |> visit("/batches")
      |> click(".pyro-notifications [data-part~=trigger]")
      |> click(".pyro-notifications [data-part~=open]", "mentioned you")
      |> assert_path("/shipments/#{shipment.id}")
      |> assert_has("h1", text: "S-2026-011")
    end
  end

  describe "the app's shortcuts" do
    test "G then D goes to the dashboard", %{conn: conn} do
      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      |> press("body", "g")
      |> press("body", "d")
      |> assert_path("/")
      |> assert_has("h1", text: "Dashboard")
    end

    test "a batch: T adds a test, C opens the comments, A asks to move it on", %{conn: conn} do
      batch =
        Batch
        |> Ash.Query.filter(batch_number == "B-2026-040")
        |> Ash.read_one!(authorize?: false)

      conn
      |> visit("/batches/#{batch.id}")
      |> assert_has("button[data-shortcut='BreweryWeb.BatchPage:add_test'] kbd", text: "T")
      |> press("body", "t")
      |> assert_has("#{@modal} h2", text: "New quality test")
      |> press("#{@modal} h2", "Escape")
      |> refute_has(@modal)
      |> press("body", "c")
      |> assert_has("#{@drawer} h1", text: "Comments on B-2026-040")
      |> press("#{@drawer} h1", "Escape")
      |> refute_has(@drawer)
      |> press("body", "a")
      |> assert_has("[role=alertdialog]", text: "Move the batch to its next stage?")
      |> click_button("Cancel")
    end

    test "a recipe: R revises it back to a draft", %{conn: conn} do
      recipe = Recipe |> Ash.Query.filter(name == "Hazy Daze") |> Ash.read_one!(authorize?: false)

      conn
      |> visit("/recipes/#{recipe.id}")
      |> assert_has("h1", text: "Hazy Daze")
      |> press("body", "r")
      |> assert_has("[aria-current=step]", text: "Draft")

      assert_eventually(fn -> Ash.get!(Recipe, recipe.id, authorize?: false).status == :draft end)
    end

    test "a shipment: S asks to submit it, L adds a line", %{conn: conn} do
      draft =
        Shipment |> Ash.Query.filter(number == "S-2026-014") |> Ash.read_one!(authorize?: false)

      conn
      |> visit("/shipments/#{draft.id}")
      |> assert_has("h1", text: "S-2026-014")
      |> press("body", "l")
      |> assert_has("#{@modal} h2", text: "New shipment line")
      |> press("#{@modal} h2", "Escape")
      |> refute_has(@modal)
      |> press("body", "s")
      |> assert_has("[role=alertdialog]", text: "Submit the shipment for approval?")
      |> click_button("Confirm")

      assert_eventually(fn ->
        Ash.get!(Shipment, draft.id, authorize?: false).status == :awaiting_approval
      end)
    end

    test "New shipment: Mod+Enter adds a line", %{conn: conn} do
      conn
      |> visit("/shipments/new")
      |> assert_has("h1", text: "New shipment")
      |> refute_has("[data-line]")
      |> press("body", "Control+Enter")
      |> assert_has("[data-line]", count: 1)
      |> press("body", "Control+Enter")
      |> assert_has("[data-line]", count: 2)
    end
  end
end
