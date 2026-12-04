defmodule BreweryWeb.Browser.ShortcutsBrowserTest do
  @moduledoc """
  The keyboard shortcuts in headless Chromium, over the demo data: a
  page's command (`:shortcut`) runs its action, `?` opens KeyboardHelp
  (in BreweryWeb.Shell) with the page's commands, and a command whose
  keys the user changed keeps them after a reload (`localStorage`) and in
  another browser (`PyroManiac.Preferences`). PyroManiac's built-in
  commands: V and Shift+V switch the view, J and K are Next and Previous
  record, Mod+S saves a form; and FilterBar's F goes to the filter.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory

  require Ash.Query

  @moduletag :playwright

  @new_batch "button[data-shortcut='BreweryWeb.BatchesPage:new_batch']"
  @help ".pyro-keyboard-help dialog[open]"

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

  # The batches of the list, which Next and Previous record go through.
  defp batches, do: Ash.count!(Brewery.Production.Batch, authorize?: false)

  test "a page's shortcut runs its action", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("#{@new_batch} kbd", text: "N")
    |> press("body", "n")
    |> within("dialog[open]", &assert_has(&1, "h2", text: "New batch"))
  end

  test "? opens KeyboardHelp with the page's shortcuts, by their part of the page",
       %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has(@new_batch)
    |> press("body", "?")
    |> within(@help, fn help ->
      help
      |> assert_has("h2", text: "Keyboard shortcuts")
      |> assert_has("[data-part~=group-heading]", text: "This page")
      |> assert_has("[data-part~=row]", text: "New batch")
      |> assert_has("[data-part~=row]", text: "Export CSV")
      |> assert_has("[data-part~=row]", text: "Dashboard")
      |> click_button("Close")
    end)
    |> refute_has(@help)
  end

  # The account menu's Keyboard shortcuts opens KeyboardHelp, and closes
  # the account panel.
  test "the account menu's Keyboard shortcuts opens KeyboardHelp", %{conn: conn} do
    panel = ".pyro-account-menu [role=dialog]:popover-open"

    conn
    |> visit("/batches")
    |> assert_has(@new_batch)
    |> click_button("Account: Alex Admin")
    |> click_button("#{panel} button", "Keyboard shortcuts")
    |> within(@help, &assert_has(&1, "h2", text: "Keyboard shortcuts"))
    |> refute_has(panel)
  end

  test "a shortcut that the user changed keeps its new keys after a reload", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has(@new_batch)
    |> press("body", "?")
    |> click_button("#{@help} [aria-label='Change: New batch']", "Change")
    |> press("#{@help} [data-part~=change][aria-pressed=true]", "b")
    |> assert_has("#{@help} [role=status]", text: "Saved.")
    |> visit("/batches")
    |> assert_has("#{@new_batch} kbd", text: "B")
    # The old key does nothing; the new one opens the form.
    |> press("body", "n")
    |> refute_has("dialog[open]")
    |> press("body", "b")
    |> within("dialog[open]", &assert_has(&1, "h2", text: "New batch"))
  end

  test "the user's keys are kept on the server and apply in another browser",
       %{conn: conn, admin: admin} do
    conn
    |> visit("/batches")
    |> assert_has(@new_batch)
    |> press("body", "?")
    |> click_button("#{@help} [aria-label='Change: New batch']", "Change")
    |> press("#{@help} [data-part~=change][aria-pressed=true]", "b")
    |> assert_has("#{@help} [role=status]", text: "Saved.")

    assert_eventually(fn ->
      case PyroManiac.Preferences.values(Brewery.Accounts.UserPreferences, admin) do
        %{"pyro-shortcuts" => keys} ->
          Jason.decode!(keys) == %{"BreweryWeb.BatchesPage:new_batch" => "B"}

        _ ->
          false
      end
    end)

    # Another browser: the saved keys apply.
    conn
    |> evaluate("localStorage.clear()")
    |> visit("/batches")
    |> assert_has("#{@new_batch} kbd", text: "B")
    |> press("body", "b")
    |> within("dialog[open]", &assert_has(&1, "h2", text: "New batch"))
  end

  describe "PyroManiac's built-in commands" do
    @tab "[role=tab][aria-selected=true]"
    @modal ".pyro-dialog dialog[open]"

    test "V and Shift+V switch the view of a list", %{conn: conn} do
      conn
      |> visit("/batches")
      |> assert_has(@tab, text: "Table")
      |> assert_has("[role=tab][data-shortcut='PyroManiac:view_next']", text: "Board")
      |> press("body", "v")
      |> assert_has(@tab, text: "Board")
      |> assert_has("[role=tab][data-shortcut='PyroManiac:view_next']", text: "Calendar")
      |> press("body", "Shift+V")
      |> assert_has(@tab, text: "Table")
      # Around the ends: Previous view from the first is the last.
      |> press("body", "Shift+V")
      |> assert_has(@tab, text: "By stage")
    end

    test "F moves the focus to the filter's first field", %{conn: conn} do
      conn
      |> visit("/batches")
      |> assert_has("[role=search][data-shortcut='Pyro.Components.FilterBar:filter']")
      |> press("body", "f")
      |> assert_has("[role=search] input[aria-label='Batch number']:focus")
    end

    test "J and K are Next and Previous record in a layer", %{conn: conn} do
      conn
      |> visit("/batches")
      |> click_link("B-2026-040")
      |> assert_has("#{@modal} [data-part=record-position]", text: "1 of #{batches()}")
      |> press("#{@modal} button[aria-label='Previous record']", "j")
      |> assert_has("#{@modal} h1", text: "B-2026-039")
      |> assert_has("#{@modal} [data-part=record-position]", text: "2 of #{batches()}")
      |> press("#{@modal} button[aria-label='Next record']", "k")
      |> assert_has("#{@modal} h1", text: "B-2026-040")
    end

    test "Save of a form is Mod+S, listed in the help of its dialog", %{conn: conn} do
      save = "#{@modal} button[data-shortcut='PyroManiac:save']"

      conn
      |> visit("/batches")
      |> press("body", "n")
      |> assert_has("#{@modal} h2", text: "New batch")
      |> assert_has("#{save} kbd", text: "Ctrl+S")
      |> assert_has("#{save}[aria-keyshortcuts='Control+S']")
      |> press(save, "?")
      |> within(@help, fn help ->
        help
        |> assert_has("[data-part~=group-heading]", text: "New batch")
        |> assert_has("[data-part~=row]", text: "Save")
      end)
    end
  end

  defp assert_eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the condition did not hold")
      true -> Process.sleep(100) && assert_eventually(fun, tries - 1)
    end
  end
end
