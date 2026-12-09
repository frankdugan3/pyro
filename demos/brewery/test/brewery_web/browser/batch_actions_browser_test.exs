defmodule BreweryWeb.Browser.BatchActionsBrowserTest do
  @moduledoc """
  More of the batches in headless Chromium, over the demo data: the
  header counts the batches that the filter finds (the read's `count`);
  the selected batches move on together (`bulk(advance, ...)`); a
  batch's danger zone shows only to a user who may dump it (`:pm-if-can`), and
  its Dump asks first, then opens the action's form, which dumps the
  batch; leaving that form with unsaved notes asks first (`:pm-draft="guard"`);
  the Quality tab is read ahead (`:pm-preload`); and the quality tests' saved
  filters stay in the browser (`:pm-saved-filters="client"`).

      mise run test:browser-assets
      mise run test:browser -- test/brewery_web/browser/batch_actions_browser_test.exs
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.Batch
  alias PhoenixTest.Playwright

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

  defp planned(n) do
    Batch
    |> Ash.Query.filter(stage == :planned)
    |> Ash.Query.sort(batch_number: :desc)
    |> Ash.Query.limit(n)
    |> Ash.read!(authorize?: false)
  end

  defp reload(batch), do: Ash.get!(Batch, batch.id, authorize?: false)

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  test "the header counts the batches that the filter finds", %{conn: conn} do
    count =
      Batch
      |> Ash.Query.filter(contains(batch_number, "B-2026-01"))
      |> Ash.count!(authorize?: false)

    conn
    |> visit("/batches?f[q][by_number]=B-2026-01")
    |> assert_has("header [data-part=count]", text: "#{count} batches")
  end

  test "the selected batches move to their next stage together", %{conn: conn} do
    [one, two] = planned(2)

    conn
    |> visit("/batches?f[q][by_number]=B-2026-01")
    |> assert_has("a", text: one.batch_number)
    |> check("Select #{one.batch_number}")
    |> check("Select #{two.batch_number}")
    |> within("[role=toolbar][aria-label='Selected batches']", fn session ->
      click_button(session, "Next stage")
    end)
    |> assert_has("[role=alertdialog]", text: "Move the selected batches to their next stage?")
    |> click_button("Confirm")

    eventually(fn -> reload(one).stage == :brewing and reload(two).stage == :brewing end)
  end

  test "a batch's danger zone shows to an admin, and Dump asks, then dumps it with its notes",
       %{conn: conn} do
    [batch] = planned(1)

    conn
    |> visit("/batches/#{batch.id}")
    |> assert_has("h2", text: "Danger zone")
    |> click_button("Dump the batch")
    |> assert_has("[role=alertdialog]", text: "Dump the batch? It cannot be packaged after this.")
    |> click_button("Confirm")
    |> within("dialog[open]", fn session ->
      session
      |> fill_in("Notes", with: "Infected: a sour smell at day 2.", exact: false)
      |> click_button("Save")
    end)

    eventually(fn -> reload(batch).stage == :dumped end)
    assert reload(batch).notes == "Infected: a sour smell at day 2."
  end

  test "a brewer, who may not dump a batch, has no danger zone", %{conn: conn} do
    [batch] = planned(1)

    conn
    |> sign_in(user("brewer@brewery.test"))
    |> visit("/batches/#{batch.id}")
    |> assert_has("h1", text: batch.batch_number)
    |> assert_has("[role=tab]", text: "Quality")
    |> refute_has("h2", text: "Danger zone")
    |> refute_has("button", text: "Dump the batch")
  end

  test "leaving the Dump form with unsaved notes asks first", %{conn: conn} do
    [batch] = planned(1)

    conn
    |> visit("/batches/#{batch.id}")
    |> click_button("Dump the batch")
    |> click_button("Confirm")
    |> within("dialog[open]", fn session ->
      fill_in(session, "Notes", with: "Not sure yet.", exact: false)
    end)
    |> Playwright.press("dialog[open] textarea, dialog[open] input", "Escape")
    |> assert_has("[role=alertdialog]", text: "Discard the changes")
    |> click_button("Discard")
    |> refute_has("dialog[open] h2", text: "Dump")

    assert reload(batch).stage == :planned
  end

  test "the Quality tab of a batch is read ahead: it opens on its tests", %{conn: conn} do
    batch =
      Batch
      |> Ash.Query.filter(exists(quality_tests, true))
      |> Ash.Query.sort(batch_number: :desc)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    conn
    |> visit("/batches/#{batch.id}?tab=activity")
    |> assert_has("[role=tab][aria-selected=true]", text: "Activity")
    |> click("[role=tab]", "Quality")
    |> assert_has("[role=tabpanel] tbody tr")
  end

  # The PresetMenu of the quality tests' FilterBar.
  @menu ~s([role="search"][aria-label="Filters"] .pyro-preset-menu)
  @trigger @menu <> ~s( button[data-part~="trigger"][aria-haspopup="dialog"])

  test "a saved filter of the quality tests stays in the browser, across a reload",
       %{conn: conn} do
    conn
    |> visit("/quality-tests?f[q][failed]=")
    |> assert_has("h1", text: "Quality tests")
    |> click(@trigger)
    |> Playwright.click_button(nil, "Save…", exact: true)
    |> fill_in("Name", with: "Failed tests", exact: true)
    |> Playwright.click_button(nil, "Save", exact: true)
    |> assert_has(@menu <> ~s( [data-part~="apply"]), text: "Failed tests")
    |> visit("/quality-tests")
    |> click(@trigger)
    |> click(@menu <> ~s( [data-part~="apply"]), "Failed tests")
    |> assert_path("/quality-tests", query_params: %{"f" => %{"q" => %{"failed" => ""}}})

    # Kept in the browser: the server has no preset.
    assert Ash.read!(Brewery.Production.FilterPreset, authorize?: false) == []
  end
end
