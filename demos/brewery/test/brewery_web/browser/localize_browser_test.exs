defmodule BreweryWeb.Browser.LocalizeBrowserTest do
  @moduledoc """
  ash_localize in headless Chromium (plans/pyro.md, 3.1): a user whose
  language is German sees a batch's volume (a unit, in liters) and its ABV
  (a percentage) in German formats, the volume's unit inside its input,
  the texts of the templates in German, and an Ash validation error in
  German.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)

    admin =
      Brewery.Accounts.User
      |> Ash.Query.filter(email == "admin@brewery.test")
      |> Ash.read_one!(authorize?: false)
      |> Factory.signed_in()

    # The user's language, as Preferences keeps it on the server.
    Ash.create!(Brewery.Accounts.UserPreferences, %{values: %{"pyro-locale" => "de"}},
      action: :save,
      actor: admin
    )

    batch =
      admin
      |> Factory.batch(%{batch_number: "B-2026-950", stage: :fermenting, volume: 1200})
      |> Ash.update!(%{actual_og: Decimal.new("1.050"), actual_fg: Decimal.new("1.010")},
        actor: admin
      )

    conn =
      add_session_cookie(
        conn,
        [value: %{"user_token" => admin.__metadata__.token}],
        BreweryWeb.Endpoint.session_options()
      )

    %{conn: conn, batch: batch}
  end

  test "German formats of a unit and a percentage, and a German error", %{
    conn: conn,
    batch: batch
  } do
    conn
    |> visit("/batches/#{batch.id}")
    |> assert_has("h1", text: "B-2026-950")
    |> assert_has("[data-part=volume]", text: "1.200 l")
    |> assert_has("[data-part=abv]", text: "5,25 %")
    # The unit inside the volume's input box, once the Card edits.
    |> click_button("Bearbeiten")
    |> assert_has("label", text: "Volumen")
    |> assert_has("[data-part~=suffix]", text: "l", exact: true)
    |> fill_in("Sudnummer", with: "B-2026-950-TOO-LONG", exact: false)
    |> click_button("Speichern")
    |> assert_has("[data-part~=error]", text: "darf höchstens 10 Zeichen lang sein")
  end

  test "the batches table shows the volumes in German, and their sum", %{conn: conn} do
    conn
    |> visit("/batches?f[q][by_number]=B-2026-950")
    |> assert_has("a", text: "B-2026-950")
    |> assert_has("th", text: "Volumen")
    |> assert_has("td[data-column=volume]", text: "1.200 l")
    |> assert_has("tfoot [data-part='summary']", text: "1.200 l")
  end
end
