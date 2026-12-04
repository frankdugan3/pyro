defmodule BreweryWeb.Browser.AccountBrowserTest do
  @moduledoc """
  The account menu of BreweryWeb.Shell in headless Chromium, over the demo
  data: one panel (a non-modal dialog, not a menu) with the user, the
  preferences and Sign out. The theme, the density and the contrast are
  rows of icon radios, chosen by pointer or by the arrow keys; a choice
  applies at once, and stays after a reload and on the server
  (`PyroManiac.Preferences`). Language and Time zone stay selects;
  Keyboard shortcuts opens KeyboardHelp. Screenshots of the open panel, in
  the light and the dark theme: `screenshots/account-<theme>.png`.

      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test test/brewery_web/browser/account_browser_test.exs --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory

  require Ash.Query

  @moduletag :playwright

  @trigger "Account: Alex Admin"
  @panel ".pyro-account-menu [role=dialog]:popover-open"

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

  defp choice(pref, value), do: "#{@panel} [data-preference=#{pref}] [data-value=#{value}]"
  defp checked(pref, value), do: "[data-preference=#{pref}] input[value=#{value}]:checked"

  defp saved(admin), do: PyroManiac.Preferences.values(Brewery.Accounts.UserPreferences, admin)

  test "one account menu holds the user, the preferences and Sign out", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    # No Preferences button of its own.
    |> refute_has(".pyro-app-shell button", text: "Preferences")
    |> refute_has("[data-part~=trigger]", text: "Preferences")
    |> click_button(@trigger)
    |> assert_has(@panel)
    |> assert_has("#{@panel} h2", text: "Alex Admin")
    |> assert_has("#{@panel} [data-part~=detail]", text: "Role: Admin")
    |> assert_has("#{@panel} [role=group][aria-label=Preferences]")
    |> assert_has("#{@panel} [role=radiogroup]", count: 3)
    |> assert_has("#{@panel} input[type=radio][aria-label=Dark]")
    |> assert_has("#{@panel} input[type=radio][aria-label=Compact]")
    |> assert_has("#{@panel} input[type=radio][aria-label=More]")
    # No menu roles around form controls.
    |> refute_has("#{@panel} [role=menu]")
    |> refute_has("#{@panel} [role=menuitem]")
    |> assert_has("#{@panel} a", text: "Sign out")
    # Escape closes it.
    |> press(@panel, "Escape")
    |> refute_has(@panel)
  end

  test "theme, density and contrast by pointer apply, and stay after a reload and on the server",
       %{conn: conn, admin: admin} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button(@trigger)
    |> click(choice(:theme, :dark))
    |> assert_has("html[data-pyro-theme=dark]")
    |> click(choice(:density, :compact))
    |> assert_has("html[data-pyro-density=compact]")
    |> click(choice(:contrast, :more))
    |> assert_has("html[data-pyro-contrast=more]")
    |> assert_has(checked(:theme, :dark))
    |> assert_has(checked(:density, :compact))
    |> assert_has(checked(:contrast, :more))
    # A reload: the choices apply and show.
    |> visit("/batches")
    |> assert_has(
      "html[data-pyro-theme=dark][data-pyro-density=compact][data-pyro-contrast=more]"
    )
    |> click_button(@trigger)
    |> assert_has(checked(:theme, :dark))
    |> assert_has(checked(:density, :compact))
    |> assert_has(checked(:contrast, :more))

    assert_eventually(fn ->
      saved(admin) |> Map.take(~w(data-pyro-theme data-pyro-density data-pyro-contrast)) ==
        %{
          "data-pyro-theme" => "dark",
          "data-pyro-density" => "compact",
          "data-pyro-contrast" => "more"
        }
    end)

    # Another browser: the saved choices apply, and the rows show them.
    conn
    |> evaluate("localStorage.clear()")
    |> visit("/today")
    |> assert_has(
      "html[data-pyro-theme=dark][data-pyro-density=compact][data-pyro-contrast=more]"
    )
    |> click_button(@trigger)
    |> assert_has(checked(:theme, :dark))
    |> assert_has(checked(:density, :compact))
  end

  test "the arrow keys move in a row and choose, and the choice stays after a reload",
       %{conn: conn, admin: admin} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button(@trigger)
    # The theme starts at System, its last value: Left goes to Dark.
    |> assert_has(checked(:theme, :system))
    |> press("#{@panel} #{checked(:theme, :system)}", "ArrowLeft")
    |> assert_has("html[data-pyro-theme=dark]")
    |> assert_has("#{@panel} input[value=dark]:focus:checked")
    # Density: Right from Comfortable to Compact.
    |> press("#{@panel} #{checked(:density, :comfortable)}", "ArrowRight")
    |> assert_has("html[data-pyro-density=compact]")
    # Contrast: Right from System to Standard, then More.
    |> press("#{@panel} #{checked(:contrast, :system)}", "ArrowRight")
    |> assert_has("html[data-pyro-contrast=standard]")
    |> press("#{@panel} #{checked(:contrast, :standard)}", "ArrowRight")
    |> assert_has("html[data-pyro-contrast=more]")
    |> visit("/batches")
    |> assert_has(
      "html[data-pyro-theme=dark][data-pyro-density=compact][data-pyro-contrast=more]"
    )

    assert_eventually(fn ->
      saved(admin)["data-pyro-contrast"] == "more" and saved(admin)["data-pyro-theme"] == "dark"
    end)
  end

  test "language and time zone are still selects, and apply", %{conn: conn, admin: admin} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button(@trigger)
    |> assert_js(
      "[...document.querySelectorAll('#{@panel} select')].map((s) => s.name + ':' + s.options[0].text)",
      ["language:System", "time_zone:System"]
    )
    |> within(@panel, &select(&1, "Time zone", option: "Asia/Tokyo", exact: false))

    assert_eventually(fn -> saved(admin)["pyro-time-zone"] == "Asia/Tokyo" end)

    conn
    |> visit("/batches")
    |> click_button(@trigger)
    |> assert_js("document.querySelector('#{@panel} select[name=time_zone]').value", "Asia/Tokyo")
    |> within(@panel, &select(&1, "Language", option: "Deutsch", exact: false))
    # German after a reload: the library's labels too.
    |> visit("/batches")
    |> click_button("Konto: Alex Admin")
    |> assert_has("#{@panel} label", text: "Sprache")

    assert_eventually(fn -> saved(admin)["pyro-locale"] == "de" end)
  end

  test "Keyboard shortcuts in the account menu opens KeyboardHelp", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button(@trigger)
    |> click_button("#{@panel} button", "Keyboard shortcuts")
    |> assert_has(".pyro-keyboard-help dialog[open] h2", text: "Keyboard shortcuts")
    |> refute_has(@panel)
  end

  test "the Command palette button opens the palette, as Ctrl+K does", %{conn: conn} do
    button = "button[aria-label='Command palette']"
    palette = ".pyro-command-palette dialog[open]"

    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    # After the notifications, before the account.
    |> assert_has(".pyro-notifications + .pyro-icon-button[aria-label='Command palette']")
    |> assert_js(
      "document.querySelector(\"#{button} [data-part~=shortcut]\").textContent",
      "Ctrl K"
    )
    |> click(button)
    |> assert_has(palette)
    |> assert_has("#{palette} input:focus")
    |> press("#{palette} input", "Escape")
    |> refute_has(palette)
    |> press("body", "Control+k")
    |> assert_has(palette)
    |> press("#{palette} input", "Control+k")
    |> refute_has(palette)
  end

  test "Sign out in the account menu signs out", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> click_button(@trigger)
    |> click_link("#{@panel} a", "Sign out")
    |> assert_path("/sign-out")
    |> refute_has(".pyro-shell")
  end

  for theme <- [:light, :dark] do
    @tag browser_context_opts: [viewport: %{width: 1440, height: 900}, color_scheme: theme]
    test "the open account panel in the #{theme} theme", %{conn: conn} do
      theme = unquote(theme)

      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      |> click_button(@trigger)
      |> assert_has(@panel)
      |> screenshot("account-#{theme}.png")
      |> press("#{@panel} [data-preference=density] input:checked", "Tab")
      |> screenshot("account-#{theme}-focus.png")
    end
  end

  defp assert_js(conn, js, expected) do
    conn = evaluate(conn, js, fn value -> send(self(), {:js, value}) end)
    assert_received {:js, ^expected}
    conn
  end

  defp assert_eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the condition did not hold")
      true -> Process.sleep(100) && assert_eventually(fun, tries - 1)
    end
  end
end
