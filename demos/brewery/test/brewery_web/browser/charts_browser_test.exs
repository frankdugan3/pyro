defmodule BreweryWeb.Browser.ChartsBrowserTest do
  @moduledoc """
  The dashboard and the charts in headless Chromium, over the demo data
  (priv/repo/seeds.exs): the dashboard's metrics, calendar, batches by
  stage and latest tests; each chart of Reports with its data; a bar, a
  slice and a pivot cell that open the list filtered by their group; and
  the counts of the quick searches of a FilterBar (`:pm-search-counts`).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, Ingredient, Shipment}
  alias PlaywrightEx.Page

  require Ash.Query

  @moduletag :playwright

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

  defp count(query), do: Ash.count!(query, authorize?: false)

  defp first_batch(stage) do
    Batch
    |> Ash.Query.filter(stage == ^stage)
    |> Ash.Query.sort(batch_number: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read_one!(authorize?: false)
  end

  test "the dashboard: what needs attention, the calendar, the batches by stage, the tests",
       %{conn: conn} do
    active =
      Batch
      |> Ash.Query.filter(stage in [:brewing, :fermenting, :conditioning, :packaging])
      |> count()

    late = Batch |> Ash.Query.for_read(:late) |> count()
    low = Ingredient |> Ash.Query.filter(stock_kg < reorder_level_kg) |> count()
    pending = Shipment |> Ash.Query.filter(status == :awaiting_approval) |> count()

    conn
    |> visit("/")
    |> assert_has("h1", text: "Dashboard")
    |> assert_metric("In production", active)
    |> assert_metric("Late batches", late)
    |> assert_metric("Low stock", low)
    |> assert_metric("To approve", pending)
    |> assert_has("h2", text: "Brew calendar")
    |> assert_has("h2", text: "Batches by stage")
    |> assert_has(".pyro-donut-chart [data-part~='link']", text: "Fermenting")
    |> assert_has("h2", text: "Latest quality tests")
    # The metric opens its list, filtered.
    |> click("a[data-part='body']", "Low stock")
    |> assert_path("/ingredients", query_params: %{"f" => %{"low_stock?" => "true"}})
    |> assert_has("h1", text: "Ingredients")
  end

  defp assert_metric(session, label, n) do
    assert_has(
      session,
      "[role='group']:has([data-part='label']:text-is('#{label}')) [data-part='number']",
      text: Integer.to_string(n),
      exact: true
    )
  end

  test "a metric's call to action is part of its link, which opens the list filtered",
       %{conn: conn} do
    metric = "a[data-part='body']:has([data-part='label']:text-is('Low stock'))"

    conn
    |> visit("/")
    |> assert_has("#{metric}[data-level='danger'] [data-part='icon']")
    |> assert_has("#{metric} [data-part='action']", text: "Reorder")
    # One link: the badge is inside the metric's link, not a link of its own.
    |> refute_has("#{metric} a")
    |> click("#{metric} [data-part='action']", "Reorder")
    |> assert_path("/ingredients", query_params: %{"f" => %{"low_stock?" => "true"}})
    |> assert_has("h1", text: "Ingredients")
  end

  # The middle of a slice's arc, on the page: its circle's dash, from its
  # offset (the ring is 100 units around, from three o'clock, clockwise).
  defp slice_point(conn, id) do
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

    evaluate(conn, js, fn %{"x" => x, "y" => y} -> send(self(), {:slice_point, x, y}) end)
    assert_received {:slice_point, x, y}
    {x, y}
  end

  defp mouse(conn, fun) do
    unwrap(conn, fn %{page_id: page_id} -> {:ok, _} = fun.(page_id) end)
  end

  test "a slice of the donut shows its tip on hover, and a press opens the batches of its stage",
       %{conn: conn} do
    fermenting = first_batch(:fermenting)
    count = Batch |> Ash.Query.filter(stage == :fermenting) |> count()
    slice = ".pyro-donut-chart [data-part~='slice'][data-id='fermenting']"

    conn =
      conn
      |> visit("/")
      |> assert_has("#{slice} a[aria-label^='Fermenting: #{count},']")

    {x, y} = slice_point(conn, "fermenting")

    conn
    |> mouse(&Page.mouse_move(&1, x: x, y: y, timeout: 5000))
    |> assert_has(".pyro-donut-chart [data-part~='tip']:popover-open",
      text: "Fermenting: #{count} ("
    )
    |> mouse(&Page.mouse_down(&1, timeout: 5000))
    |> mouse(&Page.mouse_up(&1, timeout: 5000))
    |> assert_path("/batches", query_params: %{"f" => %{"stage" => "fermenting"}})
    |> assert_has("a", text: fermenting.batch_number, exact: true)
  end

  test "a slice's link has the focus by keyboard, and shows its tip", %{conn: conn} do
    slice = ".pyro-donut-chart [data-part~='slice'][data-id='fermenting'] a"

    conn
    |> visit("/")
    |> assert_has(slice)
    |> evaluate("document.querySelector(#{Jason.encode!(slice)}).focus()")
    |> assert_has(".pyro-donut-chart [data-part~='tip']:popover-open", text: "Fermenting: ")
  end

  test "a slice of the dashboard's donut opens the batches of its stage", %{conn: conn} do
    fermenting = first_batch(:fermenting)
    complete = first_batch(:complete)

    conn
    |> visit("/")
    |> click(".pyro-donut-chart [data-part~='link']", "Fermenting")
    |> assert_path("/batches", query_params: %{"f" => %{"stage" => "fermenting"}})
    |> assert_has("button", text: "Stage is Fermenting", exact: true)
    |> assert_has("a", text: fermenting.batch_number, exact: true)
    |> refute_has("a", text: complete.batch_number, exact: true)
  end

  test "Reports: each chart with its data", %{conn: conn} do
    conn
    |> visit("/reports")
    |> assert_has("h1", text: "Reports")
    # Metrics with their sparklines.
    |> assert_has("[data-part='label']", text: "Volume brewed this month")
    |> assert_has(".pyro-sparkline svg")
    # The line of the volume by week: a point a week, its axes.
    |> assert_has("h2", text: "Volume brewed by week")
    |> assert_has(".pyro-line-chart [data-part~='marker']")
    |> assert_has(".pyro-line-chart [data-part~='axis-tick']")
    |> assert_has(".pyro-line-chart [data-part~='tick']")
    # The lowest, average and highest pH: three series, with a legend.
    |> assert_has(".pyro-line-chart [data-part~='legend-item']", text: "Lowest")
    |> assert_has(".pyro-line-chart [data-part~='legend-item']", text: "Average")
    |> assert_has(".pyro-line-chart [data-part~='legend-item']", text: "Highest")
    # The table of the data, under "Show data".
    |> click(".pyro-line-chart:has([data-part~='legend']) summary", "Show data")
    |> assert_has(".pyro-line-chart caption", text: "Lowest, average and highest pH by week")
    |> assert_has(".pyro-line-chart th", text: "Average")
    # Bars: by stage, the volume in the tanks, the stock by kind.
    |> assert_has(".pyro-bar-chart caption", text: "Batches by stage")
    |> assert_has(".pyro-bar-chart tr[data-id='fermenting'] [data-part='link']",
      text: "Fermenting"
    )
    |> assert_has(".pyro-bar-chart caption", text: "Volume in the tanks")
    |> assert_has(".pyro-bar-chart [data-part='link']", text: "FV-1")
    |> assert_has(".pyro-bar-chart caption", text: "Stock by kind")
    |> assert_has(".pyro-bar-chart [data-part='link']", text: "Malt")
    # Stacked bars: the volume by recipe and stage.
    |> assert_has(".pyro-stacked-bar-chart caption", text: "Volume by recipe and stage")
    |> assert_has(".pyro-stacked-bar-chart", text: "Hazy Daze")
    # The shipments by month and customer, and by carrier.
    |> assert_has(".pyro-area-chart svg")
    |> click(".pyro-area-chart summary", "Show data")
    |> assert_has(".pyro-area-chart caption", text: "Shipments by month and customer")
    |> assert_has(".pyro-donut-chart", text: "Truck")
  end

  # The charts and tables are tiles of a grid: two or more on a line of a
  # 1440 pixel screen, the last line without a gap, and the metrics fill a
  # line; Today's pivot table fits its tile.
  @tag browser_context_opts: [viewport: %{width: 1440, height: 900}]
  test "the dashboards at 1440 pixels: tiles side by side", %{conn: conn} do
    for {path, ready} <- [
          {"/", ".pyro-donut-chart [data-part~='link']"},
          {"/today", ".pyro-pivot-table a"},
          {"/reports", ".pyro-line-chart [data-part~='marker']"}
        ] do
      conn
      |> visit(path)
      |> assert_has(ready)
      |> evaluate(
        """
        (() => {
          const boxes = (selector) => [...document.querySelectorAll(selector)].map((t) => t.getBoundingClientRect());
          const most = (selector) => {
            const tiles = boxes(selector);
            return Math.max(...tiles.map((a) => tiles.filter((t) => Math.abs(t.top - a.top) < 2).length));
          };
          const grid = document.querySelector('.pyro-dashboard-grid:not([data-size="tile"])').getBoundingClientRect();
          const tiles = boxes('.pyro-dashboard-grid:not([data-size="tile"]) > .pyro-dashboard-tile');
          const scroll = document.querySelector('.pyro-pivot-table [data-part~="scroll"]');
          return [most('.pyro-dashboard-grid:not([data-size="tile"]) > .pyro-dashboard-tile'),
                  most('.pyro-dashboard-grid[data-size="tile"] > *'),
                  Math.round(grid.right - tiles[tiles.length - 1].right),
                  scroll ? scroll.scrollWidth - scroll.clientWidth : 0];
        })()
        """,
        fn [tiles, metrics, gap, overflow] ->
          assert tiles >= 2, "#{path}: at most #{tiles} tile(s) on a line"
          assert metrics >= 3, "#{path}: #{metrics} metrics on the first line"
          assert gap <= 1, "#{path}: a gap of #{gap}px after the last tile"
          assert overflow <= 1, "#{path}: the pivot table scrolls by #{overflow}px"
        end
      )
    end
  end

  test "a bar of Reports opens the batches of its stage", %{conn: conn} do
    brewing = first_batch(:brewing) || first_batch(:fermenting)
    complete = first_batch(:complete)

    conn
    |> visit("/reports")
    |> click(
      ".pyro-bar-chart tr[data-id='#{brewing.stage}'] [data-part='link']",
      brewing.stage |> to_string() |> String.capitalize()
    )
    |> assert_path("/batches", query_params: %{"f" => %{"stage" => to_string(brewing.stage)}})
    |> assert_has("a", text: brewing.batch_number, exact: true)
    |> refute_has("a", text: complete.batch_number, exact: true)
  end

  test "a cell of Today's pivot opens the batches of its brewer and stage", %{conn: conn} do
    batch = first_batch(:complete) |> Ash.load!(:brewer, authorize?: false)

    conn
    |> visit("/today")
    |> click(
      ".pyro-pivot-table tr[data-id='#{batch.brewer_id}'] [data-column='complete'] a",
      ""
    )
    |> assert_path("/batches",
      query_params: %{"f" => %{"brewer_id" => batch.brewer_id, "stage" => "complete"}}
    )
    |> assert_has("a", text: batch.batch_number, exact: true)
  end

  test "the counts of the quick searches beside them", %{conn: conn} do
    late = Batch |> Ash.Query.for_read(:late) |> count()
    low = Ingredient |> Ash.Query.filter(stock_kg < reorder_level_kg) |> count()

    conn
    |> visit("/batches")
    |> assert_has("button[aria-pressed] [data-part='search-count']",
      text: Integer.to_string(late),
      exact: true
    )
    |> visit("/ingredients")
    |> assert_has("button[aria-pressed] [data-part='search-count']",
      text: Integer.to_string(low),
      exact: true
    )
  end
end
