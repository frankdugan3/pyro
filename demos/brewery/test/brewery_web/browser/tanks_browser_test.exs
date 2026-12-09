defmodule BreweryWeb.Browser.TanksBrowserTest do
  @moduledoc """
  The tanks (pages from `mix pyro_maniac.gen.page`) in headless Chromium,
  over the demo data: the list is in the menu, its Ready search finds the
  tanks that are available, and a row's Start cleaning asks first, then
  takes the tank out of service; a tank opens as a modal with its batches
  and Mark available; its cleaning note shows only to a user who may
  clean it (`:pm-if-can`); New tank creates one.

      mise run test:browser-assets
      mise run test:browser -- test/brewery_web/browser/tanks_browser_test.exs
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.Tank

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    %{conn: sign_in(conn, user("admin@brewery.test"))}
  end

  defp user(email) do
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

  defp tank(name), do: Tank |> Ash.Query.filter(name == ^name) |> Ash.read_one!(authorize?: false)

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  test "the tanks are in the menu, and Ready finds the available ones", %{conn: conn} do
    conn
    |> visit("/")
    |> click("nav a", "Tanks")
    |> assert_has("h1", text: "Tanks")
    |> assert_has("a", text: "FV-1")
    |> visit("/tanks?f[q][ready]=")
    |> assert_has("a", text: "BT-2")
    |> assert_has("a", text: "MT-1")
    |> refute_has("a", text: "FV-1")
  end

  test "a row's Start cleaning asks first, then takes the tank out of service", %{conn: conn} do
    bt2 = tank("BT-2")

    conn
    |> visit("/tanks")
    |> click("tr[data-id='#{bt2.id}'] button[aria-label='Actions for BT-2']")
    |> click("[role=menu]:popover-open [role=menuitem]", "Start cleaning")
    |> assert_has("[role=alertdialog]", text: "Take the tank out of service to clean it?")
    |> click_button("Confirm")
    |> assert_has("tr[data-id='#{bt2.id}'] td", text: "Cleaning")

    eventually(fn -> tank("BT-2").status == :cleaning end)
  end

  test "a tank opens as a modal with its batches, and Mark available readies it",
       %{conn: conn} do
    fv4 = tank("FV-4")

    conn
    |> visit("/tanks")
    |> click("a", "FV-4")
    |> within("dialog[open]", fn session ->
      session
      |> assert_has("h1", text: "FV-4")
      |> assert_has("[data-part=cleaning-note]", text: "Clean the tank after each batch")
      |> assert_has("h2", text: "Batches")
      |> click_button("Mark available")
      |> assert_has("header", text: "Available")
    end)

    eventually(fn -> tank("FV-4").status == :available end)
    assert tank("FV-4").last_cleaned_on == Date.utc_today()
    assert fv4.status == :cleaning
  end

  test "a viewer, who may not clean a tank, has no cleaning note", %{conn: conn} do
    fv4 = tank("FV-4")

    conn
    |> sign_in(user("viewer@brewery.test"))
    |> visit("/tanks/#{fv4.id}")
    |> assert_has("h1", text: "FV-4")
    |> refute_has("[data-part=cleaning-note]")
    |> refute_has("button", text: "Start cleaning")
  end

  test "New tank creates a tank", %{conn: conn} do
    conn
    |> visit("/tanks")
    |> click_button("New tank")
    |> within("dialog[open]", fn session ->
      session
      |> fill_in("Name", with: "FV-5", exact: false)
      |> fill_in("Capacity", with: "1500", exact: false)
      |> click_button("Save")
    end)
    |> assert_has("a", text: "FV-5")

    eventually(fn -> tank("FV-5") != nil end)
  end
end
