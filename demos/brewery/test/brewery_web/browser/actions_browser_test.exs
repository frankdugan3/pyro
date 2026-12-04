defmodule BreweryWeb.Browser.ActionsBrowserTest do
  @moduledoc """
  The actions and forms of the pages (`:run`, `:form`, `:field`, `:edit`)
  in headless Chromium, over the demo data: a create in a dialog, an
  action with its confirmation, an action that the actor may not run, an
  inline edit, a field's error, a recovered draft, and an edit conflict.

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
    admin = user("admin@brewery.test")
    %{conn: sign_in(conn, admin), admin: admin}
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

  defp first(query) do
    query
    |> Ash.Query.sort(batch_number: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read_one!(authorize?: false)
  end

  defp planned, do: Batch |> Ash.Query.filter(stage == :planned) |> first()
  defp in_production, do: Batch |> Ash.Query.filter(stage != :planned) |> first()

  defp reload(batch), do: Ash.get!(Batch, batch.id, authorize?: false)

  # The browser saves on its own time: the record changes soon.
  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  test "New batch: the form in a dialog creates the batch", %{conn: conn} do
    recipe =
      Recipe |> Ash.Query.sort(:name) |> Ash.Query.limit(1) |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/batches")
    |> click_button("New batch")
    |> within("dialog[open]", fn session ->
      session
      |> assert_has("h2", text: "New batch")
      |> fill_in("Batch number", with: "B-T-01", exact: false)
      |> select("Recipe", option: recipe.name, exact: false)
      |> click_button("Save")
    end)
    |> assert_has("a", text: "B-T-01", exact: true)

    assert %{recipe_id: recipe_id} =
             Batch |> Ash.Query.filter(batch_number == "B-T-01") |> first()

    assert recipe_id == recipe.id
  end

  # The row's menu: its trigger, named by the batch, and its open list.
  defp row_menu(b), do: "tr[data-id='#{b.id}'] button[aria-label='Actions for #{b.batch_number}']"
  @open_menu "[role=menu]:popover-open"

  test "the row's menu: Next stage asks first, then moves the batch on", %{conn: conn} do
    planned = planned()

    conn
    |> visit("/batches?f[q][by_number]=#{planned.batch_number}")
    |> click(row_menu(planned))
    |> click("#{@open_menu} [role=menuitem]", "Next stage")
    |> refute_has(@open_menu)
    |> assert_has("[role=alertdialog]", text: "Move the batch to its next stage?")
    |> click_button("Confirm")
    |> refute_has("[role=alertdialog][open]")

    eventually(fn -> reload(planned).stage == :brewing end)
  end

  test "the row's menu: Delete is a danger item that asks first", %{conn: conn} do
    planned = planned()

    conn
    |> visit("/batches?f[q][by_number]=#{planned.batch_number}")
    |> click(row_menu(planned))
    |> assert_has("#{@open_menu} [role=separator]")
    |> assert_has("#{@open_menu} [role=menuitem][data-danger]", text: "Delete")
    |> click("#{@open_menu} [role=menuitem]", "Delete")
    |> assert_has("[role=alertdialog]", text: "Delete the batch? Its quality tests go with it.")
    |> click_button("Cancel")
    |> refute_has("[role=alertdialog][open]")

    assert reload(planned).id == planned.id
  end

  test "the row's menu by keyboard: Down opens it, the arrows move, Escape gives the focus back",
       %{conn: conn} do
    planned = planned()
    trigger = row_menu(planned)

    conn
    |> visit("/batches?f[q][by_number]=#{planned.batch_number}")
    |> assert_has(trigger)
    |> press(trigger, "ArrowDown")
    |> assert_has("#{@open_menu} [role=menuitem]:focus", text: "Start brewing")
    |> press("#{@open_menu} [role=menuitem]:focus", "ArrowDown")
    |> assert_has("#{@open_menu} [role=menuitem]:focus", text: "Next stage")
    |> press("#{@open_menu} [role=menuitem]:focus", "Escape")
    |> refute_has(@open_menu)
    |> assert_has("#{trigger}:focus")
    |> press(trigger, "Enter")
    |> assert_has("#{@open_menu} [role=menuitem]:focus", text: "Start brewing")
  end

  test "an action that the actor may not run is not shown", %{conn: conn} do
    planned = planned()

    conn
    |> sign_in(user("brewer@brewery.test"))
    |> visit("/batches?f[q][by_number]=#{planned.batch_number}")
    |> click(row_menu(planned))
    |> within(@open_menu, fn menu ->
      menu
      |> assert_has("[role=menuitem]", text: "Next stage")
      |> assert_has("[role=menuitem]", text: "Start brewing")
      |> refute_has("[role=menuitem]", text: "Dump")
      |> refute_has("[role=menuitem]", text: "Delete")
    end)
  end

  test "an inline edit: a double click on the stage, then a new stage", %{conn: conn} do
    planned = planned()
    cell = "tr[data-id='#{planned.id}'] [data-part~='cell'][data-column='stage']"

    conn
    |> visit("/batches?f[q][by_number]=#{planned.batch_number}")
    |> assert_has(cell)
    |> evaluate(
      "document.querySelector(#{Jason.encode!(cell)}).dispatchEvent(new MouseEvent('dblclick', { bubbles: true }))"
    )
    |> select("Stage", option: "Fermenting")

    eventually(fn -> reload(planned).stage == :fermenting end)
  end

  test "the batch's form: a field's error from the server", %{conn: conn} do
    b = in_production()

    conn
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: b.batch_number)
    |> fill_in("Batch number", with: "B-MUCH-TOO-LONG", exact: false)
    |> click_button("Save")
    |> assert_has(".pyro-text-input", text: "length must be")

    assert reload(b).batch_number == b.batch_number
  end

  test "the batch's form keeps a draft across a reload", %{conn: conn} do
    b = in_production()

    conn
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: b.batch_number)
    |> fill_in("Brew log", with: "Half way through the boil")
    |> reload_page()
    |> assert_has("h1", text: b.batch_number)
    |> assert_has(".pyro-notice", text: "Unsaved changes restored")
    |> assert_has("textarea", value: "Half way through the boil")
  end

  test "an edit conflict: someone saved the batch since the form opened",
       %{conn: conn, admin: admin} do
    b = in_production()

    conn =
      conn
      |> visit("/batches/#{b.id}")
      |> assert_has("h1", text: b.batch_number)
      |> fill_in("Brew log", with: "Mine")

    Ash.update!(reload(b), %{notes: "Theirs"}, actor: admin)

    conn
    |> click_button("Save")
    |> assert_has(".pyro-notice", text: "Someone changed this record since you opened it")

    assert reload(b).notes == "Theirs"
  end
end
