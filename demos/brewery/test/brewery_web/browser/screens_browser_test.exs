defmodule BreweryWeb.Browser.ScreensBrowserTest do
  @moduledoc """
  Screenshots of the dashboards (Dashboard, Reports, Today) at 1920×1080,
  1440×900 and 390×800, in the light and the dark theme, over the demo data, for a look
  by eye: `screenshots/<page>-<width>-<theme>.png`. Not part of the
  suite; run them on their own:

      BREWERY_BROWSER_TESTS=1 mix test test/brewery_web/browser/screens_browser_test.exs --only screens
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory

  require Ash.Query

  @moduletag :playwright
  @moduletag :screens

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)

    admin =
      Brewery.Accounts.User
      |> Ash.Query.filter(email == "admin@brewery.test")
      |> Ash.read_one!(authorize?: false)
      |> Factory.signed_in()

    %{
      conn:
        add_session_cookie(
          conn,
          [value: %{"user_token" => admin.__metadata__.token}],
          BreweryWeb.Endpoint.session_options()
        )
    }
  end

  @pages [
    {"/", "dashboard", "Dashboard"},
    {"/reports", "reports", "Reports"},
    {"/today", "today", "Today"}
  ]

  for {width, height} <- [{1920, 1080}, {1440, 900}, {390, 800}], theme <- [:light, :dark] do
    @tag browser_context_opts: [
           viewport: %{width: width, height: height},
           color_scheme: theme
         ]
    test "the dashboards at #{width} in the #{theme} theme", %{conn: conn} do
      for {path, name, title} <- @pages do
        conn
        |> visit(path)
        |> assert_has("h1", text: title)
        |> assert_has("[data-part~='plot'], [data-part~='table']")
        |> screenshot("#{name}-#{unquote(width)}-#{unquote(theme)}.png", full_page: true)
      end
    end
  end
end
