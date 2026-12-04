defmodule BreweryWeb.Browser.PresetsBrowserTest do
  @moduledoc """
  The presets of the batches' FilterBar in headless Chromium, over the
  demo data (priv/repo/seeds.exs): the PresetMenu in the bar's `presets`
  slot saves the filter as a preset (a `FilterPreset` record), applies,
  renames and deletes it, and opens again on its list however it closed.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias PhoenixTest.Playwright

  require Ash.Query

  @moduletag :playwright

  # The PresetMenu in the FilterBar (the search landmark "Filters"): the
  # shell has other popover triggers and panels (Notifications).
  @menu ~s([role="search"][aria-label="Filters"] .pyro-preset-menu)
  @trigger @menu <> ~s( button[data-part~="trigger"][aria-haspopup="dialog"])
  @panel @menu <> ~s( [data-part~="panel"][role="dialog"][aria-label="Presets"])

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

  test "save, apply, rename and delete a preset", %{conn: conn} do
    conn
    |> visit("/batches?f[q][late]=")
    |> assert_has("h1", text: "Batches")
    # Save: the current filter (Late) as a new preset, which is active.
    |> click(@trigger)
    |> assert_has(@panel <> ":popover-open")
    |> Playwright.click_button(nil, "Save…", exact: true)
    |> fill_in("Name", with: "Late ones", exact: true)
    |> Playwright.click_button(nil, "Save", exact: true)
    |> assert_has(@menu <> ~s( [data-part~="apply"]), text: "Late ones")
    |> assert_has(@menu <> ~s( [data-part~="summary"]), text: "Late ones")
    # Apply: a cleared filter gets the preset's back.
    |> Playwright.press(@panel, "Escape")
    |> Playwright.click_button(nil, "Clear all", exact: true)
    |> assert_path("/batches", query_params: %{})
    |> click(@trigger)
    |> click(@menu <> ~s( [data-part~="apply"]), "Late ones")
    |> assert_path("/batches", query_params: %{"f" => %{"q" => %{"late" => ""}}})
    |> refute_has(@panel <> ":popover-open")
    # Rename, in place.
    |> click(@trigger)
    |> click_button("Manage Late ones")
    |> Playwright.click_button(nil, "Rename", exact: true)
    |> fill_in("New name of Late ones", with: "Overdue")
    |> Playwright.press(@menu <> ~s( input[data-part~="rename-input"]), "Enter")
    |> assert_has(@menu <> ~s( [data-part~="apply"]), text: "Overdue")
    |> refute_has(@menu <> ~s( [data-part~="apply"]), text: "Late ones")
    # Delete: the preset goes.
    |> click_button("Manage Overdue")
    |> Playwright.click_button(nil, "Delete", exact: true)
    |> refute_has(@menu <> ~s( [data-part~="apply"]), text: "Overdue")
    |> assert_has(@menu <> ~s( [data-part~="empty"]), text: "No saved presets yet.")
  end

  test "the menu opens again on its list after a press outside closed it", %{conn: conn} do
    conn
    |> visit("/batches?f[q][late]=")
    |> assert_has("h1", text: "Batches")
    |> click(@trigger)
    |> Playwright.click_button(nil, "Save…", exact: true)
    |> fill_in("Name", with: "Late ones", exact: true)
    |> Playwright.click_button(nil, "Save", exact: true)
    |> assert_has(@menu <> ~s( [data-part~="apply"]), text: "Late ones")
    |> click_button("Manage Late ones")
    |> assert_has(@menu <> ~s( button[data-part~="manage"][aria-expanded="true"]))
    # A press outside (light dismiss) closes the panel and its open row.
    |> click("h1")
    |> refute_has(@panel <> ":popover-open")
    |> click(@trigger)
    |> assert_has(@panel <> ":popover-open")
    |> assert_has(@menu <> ~s( button[data-part~="manage"][aria-expanded="false"]))
    # The open Save form is gone too when it opens again.
    |> Playwright.click_button(nil, "Save…", exact: true)
    |> assert_has(@menu <> ~s( input[data-part~="name-input"]))
    |> click("h1")
    |> refute_has(@panel <> ":popover-open")
    |> click(@trigger)
    |> assert_has(@menu <> ~s( button[data-part~="save-open"]), text: "Save…")
    |> refute_has(@menu <> ~s( input[data-part~="name-input"]))
    # Escape steps back (the form closes, the panel stays), then closes the
    # panel, which opens again on its list.
    |> Playwright.click_button(nil, "Save…", exact: true)
    |> Playwright.press(@menu <> ~s( input[data-part~="name-input"]), "Escape")
    |> assert_has(@panel <> ":popover-open")
    |> refute_has(@menu <> ~s( input[data-part~="name-input"]))
    |> Playwright.press(@menu <> ~s( button[data-part~="save-open"]), "Escape")
    |> refute_has(@panel <> ":popover-open")
    |> click(@trigger)
    |> assert_has(@menu <> ~s( button[data-part~="save-open"]), text: "Save…")
  end
end
