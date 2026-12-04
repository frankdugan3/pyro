defmodule BreweryWeb.Browser.ColumnsBrowserTest do
  @moduledoc """
  The order of the batches' columns in headless Chromium, over the demo
  data: a column moves by its grip in the column panel (the keyboard and
  the pointer) and by the grip of its header (the pointer); the header,
  the cells and the footer follow, and a reload keeps the order, which is
  stored with the hidden columns.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test test/brewery_web/browser/columns_browser_test.exs --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias PlaywrightEx.Page

  require Ash.Query

  @moduletag :playwright

  @table ".pyro-data-table"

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

  # The ids of the headers, of the first row's cells and of the footer's
  # cells, in order.
  defp order(conn) do
    js = """
    (() => {
      const ids = (s) => [...document.querySelectorAll('#{@table} ' + s)].map((e) => e.dataset.column);
      return JSON.stringify({
        head: ids('th[data-part~="th"]'),
        cells: ids('tbody tr[data-part~="row"]:first-of-type td[data-part~="cell"]'),
        foot: ids('tfoot td[data-part~="foot-cell"]')
      });
    })()
    """

    evaluate(conn, js, fn json -> send(self(), {:order, JSON.decode!(json)}) end)
    assert_received {:order, order}
    order
  end

  defp assert_order(conn, head) do
    %{"head" => ^head, "cells" => cells, "foot" => foot} = order(conn)
    assert cells == head
    assert foot == [] or foot == head
    conn
  end

  defp head_starts_with(conn, id) do
    assert_has(conn, "#{@table} th[data-part~='th'][data-first]", text: label(id))
  end

  defp label("volume"), do: "Volume"
  defp label("stage"), do: "Stage"
  defp label("recipe"), do: "Recipe"

  # The middle of an element, or a point at `fx` of its width and `fy` of
  # its height.
  defp point(conn, selector, fx \\ 0.5, fy \\ 0.5) do
    js = """
    (() => {
      const r = document.querySelector(#{JSON.encode!(selector)}).getBoundingClientRect();
      return { x: r.left + r.width * #{fx}, y: r.top + r.height * #{fy} };
    })()
    """

    evaluate(conn, js, fn %{"x" => x, "y" => y} -> send(self(), {:point, x, y}) end)
    assert_received {:point, x, y}
    {x, y}
  end

  defp mouse(conn, fun) do
    unwrap(conn, fn %{page_id: page_id} -> {:ok, _} = fun.(page_id) end)
  end

  # A drag by the pointer, in steps, as a hand does it.
  defp pointer_drag(conn, {x1, y1}, {x2, y2}) do
    conn
    |> mouse(&Page.mouse_move(&1, x: x1, y: y1, timeout: 5000))
    |> mouse(&Page.mouse_down(&1, timeout: 5000))
    |> mouse(&Page.mouse_move(&1, x: x1 + 6, y: y1 + 6, steps: 3, timeout: 5000))
    |> mouse(&Page.mouse_move(&1, x: x2, y: y2, steps: 12, timeout: 5000))
    |> mouse(&Page.mouse_up(&1, timeout: 5000))
  end

  defp open_panel(conn) do
    conn
    |> click_button("Columns")
    |> assert_has("#{@table} [data-part~='columns-panel']:popover-open")
  end

  test "a grip in the column panel moves a column with the keyboard; a reload keeps it",
       %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      |> assert_has("#{@table} tbody tr[data-part~='row']")

    %{"head" => [first, second | rest]} = order(conn)
    assert second == "recipe"

    conn
    |> assert_order([first, second | rest])
    |> open_panel()
    |> press(
      "#{@table} [data-part~='column-grip'][aria-label='Move the column Recipe']",
      "Space"
    )
    |> press(
      "#{@table} [data-part~='column-grip'][aria-label='Move the column Recipe']",
      "ArrowUp"
    )
    |> press(
      "#{@table} [data-part~='column-grip'][aria-label='Move the column Recipe']",
      "Space"
    )
    |> head_starts_with("recipe")
    |> assert_order([second, first | rest])
    |> reload_page()
    |> assert_has("#{@table} tbody tr[data-part~='row']")
    |> head_starts_with("recipe")
    |> assert_order([second, first | rest])
  end

  test "a grip in the column panel moves a column by the pointer", %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("#{@table} tbody tr[data-part~='row']")

    %{"head" => head} = order(conn)
    assert "volume" in head

    conn = open_panel(conn)

    from =
      point(conn, "#{@table} [data-part~='column-grip'][aria-label='Move the column Volume']")

    # Into the upper half of the first line of the panel: before it.
    to = point(conn, "#{@table} [data-part~='column-item']:first-child", 0.5, 0.2)

    conn
    |> pointer_drag(from, to)
    |> head_starts_with("volume")
    |> assert_order(["volume" | List.delete(head, "volume")])
  end

  # The first body row's cell of a column: its left edge, and whether it is
  # the dragged column or one that slides aside, after two frames (the
  # preview moves the cells in a frame).
  defp cell_state(conn, column) do
    js = """
    new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => {
      const c = document.querySelector('#{@table} tbody tr[data-part~="row"] td[data-column="#{column}"]');
      resolve({
        x: c.getBoundingClientRect().left,
        dragging: c.hasAttribute('data-column-dragging'),
        shifted: c.hasAttribute('data-column-shifted') && c.style.translate !== ''
      });
    })))
    """

    evaluate(conn, js, fn state -> send(self(), {:cell, state}) end)
    assert_received {:cell, state}
    state
  end

  # While a header is dragged: the index among the other headers before
  # which it would drop (its own place when no drop is marked), after two
  # frames, so the preview has moved.
  defp drop_index(conn) do
    js = """
    new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => {
      const heads = [...document.querySelectorAll('#{@table} thead th[data-part~="th"]')];
      const dragged = heads.findIndex((th) => th.hasAttribute('data-dragging'));
      const rest = heads.filter((th) => !th.hasAttribute('data-dragging'));
      const at = rest.findIndex((th) => th.dataset.drop === 'before' || th.dataset.drop === 'after');
      resolve(at < 0 ? dragged : at + (rest[at].dataset.drop === 'after' ? 1 : 0));
    })))
    """

    evaluate(conn, js, fn index -> send(self(), {:index, index}) end)
    assert_received {:index, index}
    index
  end

  defp press_grip(conn, column, dx) do
    {x, y} = point(conn, "#{@table} th[data-column='#{column}'] [data-part~='column-handle']")

    conn =
      conn
      |> mouse(&Page.mouse_move(&1, x: x, y: y, timeout: 5000))
      |> mouse(&Page.mouse_down(&1, timeout: 5000))
      |> mouse(&Page.mouse_move(&1, x: x + dx, y: y, steps: 3, timeout: 5000))

    {conn, y}
  end

  # The pointer rests where the drop place changes (the middle of Brew day,
  # wider than Stage, beside it) and twitches by a pixel: the drop place
  # stays, though the columns slide aside under it.
  @tag browser_context_opts: [viewport: %{width: 1440, height: 900}]
  test "a pointer that rests at a boundary does not make the drop place flip", %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("#{@table} tbody tr[data-part~='row']")

    %{"head" => head} = order(conn)
    {mid, _} = point(conn, "#{@table} th[data-column='brew_date']")
    {conn, y} = press_grip(conn, "volume", -8)

    conn = mouse(conn, &Page.mouse_move(&1, x: mid, y: y, steps: 15, timeout: 5000))
    first = drop_index(conn)

    samples =
      for i <- 1..8 do
        Process.sleep(120)
        dx = if rem(i, 2) == 0, do: 1, else: -1
        mouse(conn, &Page.mouse_move(&1, x: mid + dx, y: y, timeout: 5000))
        drop_index(conn)
      end

    assert Enum.uniq([first | samples]) == [first],
           "the drop place flipped: #{inspect([first | samples])}"

    conn
    |> mouse(&Page.mouse_up(&1, timeout: 5000))
    |> assert_has("#{@table} thead th[data-part~='th']", count: length(head))
  end

  # A slow sweep of the first column across every other one: the drop place
  # only moves forward, and ends at the end.
  @tag browser_context_opts: [viewport: %{width: 1440, height: 900}]
  test "a slow sweep across the headers moves the drop place forward only", %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("#{@table} tbody tr[data-part~='row']")

    %{"head" => [first | rest] = head} = order(conn)
    {start, _} = point(conn, "#{@table} th[data-column='#{first}'] [data-part~='column-handle']")
    {stop, _} = point(conn, "#{@table} th[data-column='#{List.last(rest)}']", 0.95, 0.5)
    {conn, y} = press_grip(conn, first, 8)

    indexes =
      for x <- Enum.take_every(trunc(start + 8)..trunc(stop), 12) do
        mouse(conn, &Page.mouse_move(&1, x: x, y: y, timeout: 5000))
        drop_index(conn)
      end

    assert indexes == Enum.sort(indexes), "the drop place went back: #{inspect(indexes)}"
    assert List.last(indexes) == length(rest)

    conn
    |> mouse(&Page.mouse_up(&1, timeout: 5000))
    |> assert_order(rest ++ [first])
    |> then(fn conn ->
      assert length(head) == length(rest) + 1
      conn
    end)
  end

  @tag browser_context_opts: [viewport: %{width: 1440, height: 900}]
  test "a header's grip drags its whole column, the others make room, and a reload keeps the order",
       %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("#{@table} tbody tr[data-part~='row']")

    %{"head" => [first | _] = head} = order(conn)
    assert "stage" in head
    %{"x" => stage_x} = cell_state(conn, "stage")
    %{"x" => first_x} = cell_state(conn, first)

    {x1, y1} = point(conn, "#{@table} th[data-column='stage'] [data-part~='column-handle']")
    # Into the start of the first header: before it.
    {x2, y2} = point(conn, "#{@table} th[data-part~='th'][data-first]", 0.15, 0.5)

    conn =
      conn
      |> mouse(&Page.mouse_move(&1, x: x1, y: y1, timeout: 5000))
      |> mouse(&Page.mouse_down(&1, timeout: 5000))
      |> mouse(&Page.mouse_move(&1, x: x1 - 6, y: y1, steps: 3, timeout: 5000))
      |> mouse(&Page.mouse_move(&1, x: x2, y: y2, steps: 12, timeout: 5000))

    # Mid-drag: the column's body cells follow the pointer, and the first
    # column slides aside to open the drop place.
    stage = cell_state(conn, "stage")
    assert stage["dragging"]
    assert stage["x"] < stage_x - 100
    shifted = cell_state(conn, first)
    assert shifted["shifted"]
    assert shifted["x"] > first_x + 20

    conn
    |> screenshot("polish-column-drag-light.png")
    |> mouse(&Page.mouse_up(&1, timeout: 5000))
    |> head_starts_with("stage")
    |> assert_order(["stage" | List.delete(head, "stage")])
    |> reload_page()
    |> assert_has("#{@table} tbody tr[data-part~='row']")
    |> head_starts_with("stage")
    |> assert_order(["stage" | List.delete(head, "stage")])
  end
end
