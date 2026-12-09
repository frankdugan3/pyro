defmodule BreweryWeb.Browser.ActionsBrowserTest do
  @moduledoc """
  The actions and forms of the pages (`:pm-run`, `:pm-form`, `:pm-field`, `:pm-inline-edit`)
  in headless Chromium, over the demo data: a create in a dialog, an
  action with its confirmation, an action that the actor may not run, an
  inline edit (and its end by the table: Enter keeps it, Escape drops it),
  a new ingredient from the table's new row, a field's error, a recovered
  draft, and an edit conflict.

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

  test "an inline edit ends with the table: Enter saves the brew day, Escape drops it",
       %{conn: conn} do
    planned = planned()
    cell = "tr[data-id='#{planned.id}'] [data-part~='cell'][data-column='brew_date']"
    input = "#{cell} [data-part~='cell-editor'] input"
    day = Date.add(planned.brew_date || Date.utc_today(), 3)

    open =
      "document.querySelector(#{Jason.encode!(cell)}).dispatchEvent(new MouseEvent('dblclick', { bubbles: true }))"

    conn =
      conn
      |> visit("/batches?f[q][by_number]=#{planned.batch_number}")
      |> assert_has(cell)
      # Enter (`commit_cell`): the new day is saved.
      |> evaluate(open)
      |> assert_has(input)
      |> fill_cell(input, day)
      |> press(input, "Enter")
      |> refute_has(input)

    eventually(fn -> reload(planned).brew_date == day end)

    # Escape (`cancel_cell`): the edit is gone, the day stays.
    conn
    |> reload_page()
    |> assert_has(cell, text: Calendar.strftime(day, "%b %-d, %Y"))
    |> evaluate(open)
    |> assert_has(input)
    |> fill_cell(input, Date.add(day, 7))
    |> press(input, "Escape")
    |> refute_has(input)
    |> assert_has(cell, text: Calendar.strftime(day, "%b %-d, %Y"))

    Process.sleep(300)
    assert reload(planned).brew_date == day
  end

  test "the table's new row adds an ingredient, which the list shows", %{conn: conn} do
    # First by name, so it is on the first page.
    name = "AAA Row hop #{System.unique_integer([:positive])}"
    form = "form[data-part~='new-ingredient']"

    conn
    |> visit("/ingredients")
    |> assert_has("h1", text: "Ingredients")
    |> within(form, fn conn ->
      conn
      # A required field's label ends with its mark.
      |> fill_in("Name", with: name, exact: false)
      |> select("Kind", option: "Hop")
      |> click_button("Add ingredient")
    end)
    # The read follows the create; the row is empty again.
    |> assert_has("tbody td", text: name)
    |> assert_has("#{form} input[name='name']", value: "")

    ingredient =
      Ash.read_one!(Ash.Query.filter(Brewery.Production.Ingredient, name == ^name),
        authorize?: false
      )

    assert ingredient.kind == :hop
  end

  # A date input takes its value whole (typing goes by its segments).
  defp fill_cell(conn, selector, %Date{} = day) do
    {:ok, _} =
      PlaywrightEx.Frame.fill(conn.frame_id,
        selector: selector,
        value: Date.to_iso8601(day),
        timeout: 5000
      )

    conn
  end

  test "the batch's form: a field's error from the server", %{conn: conn} do
    b = in_production()

    conn
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: b.batch_number)
    |> click_button("Edit")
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
    |> click_button("Edit")
    |> fill_in("Brew log", with: "Half way through the boil")
    |> reload_page()
    |> assert_has("h1", text: b.batch_number)
    # The Card opens editing, with the draft.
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
      |> click_button("Edit")
      |> fill_in("Brew log", with: "Mine")

    Ash.update!(reload(b), %{notes: "Theirs"}, actor: admin)

    conn
    |> click_button("Save")
    |> assert_has(".pyro-notice", text: "Someone changed this record since you opened it")

    assert reload(b).notes == "Theirs"
  end
end
