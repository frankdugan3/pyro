defmodule BreweryWeb.Browser.PolishScreensBrowserTest do
  @moduledoc """
  Screenshots of the row menu, the export buttons, the metrics and a
  chart's tip at 1440×900, in the light and the dark theme, over the demo
  data, for a look by eye: `screenshots/polish-<what>-<theme>.png`. Not part
  of the suite; run them on their own:

      BREWERY_BROWSER_TESTS=1 mix test test/brewery_web/browser/polish_screens_browser_test.exs --only screens
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias PlaywrightEx.{Frame, Page}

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

  defp hover(conn, selector) do
    unwrap(conn, fn %{frame_id: frame_id} ->
      {:ok, _} = Frame.hover(frame_id, selector: selector, timeout: 5000)
    end)
  end

  # The middle of a slice's arc, as in the charts' test.
  defp hover_slice(conn, id) do
    js = """
    (() => {
      const c = document.querySelector('.pyro-donut-chart [data-part~="slice"][data-id="#{id}"] circle');
      const [length] = c.getAttribute('stroke-dasharray').split(' ').map(Number);
      const offset = Number(c.getAttribute('stroke-dashoffset'));
      const at = (((length / 2 - offset) % 100) + 100) % 100;
      const p = c.getPointAtLength(at * c.getTotalLength() / 100);
      const m = c.getScreenCTM();
      return { x: p.x * m.a + p.y * m.c + m.e, y: p.x * m.b + p.y * m.d + m.f };
    })()
    """

    evaluate(conn, js, fn %{"x" => x, "y" => y} -> send(self(), {:at, x, y}) end)
    assert_received {:at, x, y}

    unwrap(conn, fn %{page_id: page_id} ->
      {:ok, _} = Page.mouse_move(page_id, x: x, y: y, timeout: 5000)
    end)
  end

  for theme <- [:light, :dark] do
    @tag browser_context_opts: [viewport: %{width: 1440, height: 900}, color_scheme: theme]
    test "polish in the #{theme} theme", %{conn: conn} do
      theme = unquote(theme)

      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      |> assert_has("button[aria-label^='Actions for ']")
      |> screenshot("polish-batches-#{theme}.png")
      |> click_button("Columns")
      |> assert_has("[data-part~='columns-panel']:popover-open")
      |> screenshot("polish-columns-panel-#{theme}.png")
      |> press("[data-part~='columns-panel'] [data-part~='column-grip'] >> nth=0", "Escape")
      |> click("tbody tr:first-child button[aria-label^='Actions for ']")
      |> assert_has("[role=menu]:popover-open [role=menuitem]", text: "Delete")
      |> screenshot("polish-batches-menu-#{theme}.png")
      |> press("[role=menu]:popover-open [role=menuitem]:focus", "Escape")
      |> hover("button[aria-label='Export CSV']")
      |> assert_has("button[aria-label='Export CSV'] [data-part~=tip]", text: "Export CSV")
      |> screenshot("polish-export-tip-#{theme}.png")

      conn
      |> visit("/")
      |> assert_has("h1", text: "Dashboard")
      |> assert_has("[data-part='icon']")
      |> assert_has(".pyro-donut-chart [data-part~='slice']")
      |> screenshot("polish-dashboard-#{theme}.png", full_page: true)
      |> hover_slice("fermenting")
      |> assert_has(".pyro-donut-chart [data-part~='tip']:popover-open")
      |> screenshot("polish-chart-hover-donut-#{theme}.png")

      conn
      |> visit("/today")
      |> assert_has("h1", text: "Today")
      |> assert_has("[data-part='label']", text: "Tanks ready")
      |> screenshot("polish-today-#{theme}.png", full_page: true)

      conn
      |> visit("/reports")
      |> assert_has("h1", text: "Reports")
      |> assert_has(".pyro-bar-chart [data-part~='row'][data-id='fermenting']")
      |> hover(".pyro-bar-chart [data-part~='row'][data-id='fermenting'] [data-part~='fill']")
      |> assert_has(".pyro-bar-chart [data-part~='tip']:popover-open")
      |> screenshot("polish-chart-hover-bar-#{theme}.png")
      |> hover(".pyro-line-chart [data-part~='point'] >> nth=3")
      |> assert_has(".pyro-line-chart [data-part~='tip']:popover-open")
      |> screenshot("polish-chart-hover-line-#{theme}.png")
      |> screenshot("polish-reports-#{theme}.png", full_page: true)
    end
  end

  @tag browser_context_opts: [viewport: %{width: 1920, height: 1080}]
  test "the chart tiles at 1920", %{conn: conn} do
    for {path, name} <- [{"/", "dashboard"}, {"/today", "today"}, {"/reports", "reports"}] do
      conn
      |> visit(path)
      |> assert_has("main h1")
      |> screenshot("polish-#{name}-1920.png", full_page: true)
    end
  end
end
