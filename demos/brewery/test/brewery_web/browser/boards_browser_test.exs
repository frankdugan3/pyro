defmodule BreweryWeb.Browser.BoardsBrowserTest do
  @moduledoc """
  The board and the time views of the batches and the cellar in headless
  Chromium, over the demo data: a card moved to the next lane stays there
  after a reload (`:pm-lanes`); the calendar shows the batches of the shown
  month and reads the next one when the user goes on (`:pm-visible-range`); a bar of
  the schedule moved by a day reschedules its batch (Gantt's `move`
  running `schedule`), its end moved by a day packages it later (Gantt's
  `resize`), and its rows are grouped by stage; a batch of the calendar
  dragged to another day moves (Calendar's `move`); the timeline
  shows the batches on its axis; the cellar's board has the lanes of its
  stages, each with its limit, and refuses a task in a full lane, and its
  dynamic lanes read 20 tasks at a time (Load more); the calendar's
  batches link to the batch. While the action of a move runs (its call
  held in the browser), a moved bar, event or card stays where the user
  put it.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.Batch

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

    %{conn: conn, admin: admin}
  end

  defp batches(query) do
    query
    |> Ash.Query.sort(:batch_number)
    |> Ash.read!(authorize?: false)
  end

  defp reload_batch(id), do: Ash.get!(Batch, id, authorize?: false)

  # Waits for the server to have a change that the browser made.
  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  test "a card moved to the next lane is there after a reload", %{conn: conn} do
    [b | _] = batches(Ash.Query.filter(Batch, stage == :planned))

    conn =
      conn
      |> visit("/batches?view=board")
      |> assert_has("section[data-id='planned'] li[data-id='#{b.id}']")

    # The keyboard: Space picks the card up, Right moves it to Brewing,
    # Space drops it.
    handle = "button[aria-label='Move #{b.batch_number}']"

    conn =
      conn
      |> press(handle, " ")
      |> press(handle, "ArrowRight")
      |> press(handle, " ")
      |> assert_has("section[data-id='brewing'] li[data-id='#{b.id}']")

    assert eventually(fn -> reload_batch(b.id).stage == :brewing end)

    conn
    |> reload_page()
    |> assert_has("section[data-id='brewing'] li[data-id='#{b.id}']")
    |> refute_has("section[data-id='planned'] li[data-id='#{b.id}']")
  end

  test "the calendar shows the batches of the month, and reads the next month",
       %{conn: conn, admin: admin} do
    this_month = Date.beginning_of_month(Date.utc_today())
    next_month = Date.shift(this_month, month: 1)

    # Mid-month: each month's grid has some days of the months beside it.
    # The search keeps the month's other batches out of the grid's lanes.
    here = brew(admin, "B-CAL-1", Date.add(this_month, 12))
    there = brew(admin, "B-CAL-2", Date.add(next_month, 12))

    conn
    |> visit("/batches?view=calendar&f[q][by_number]=B-CAL")
    |> assert_has("[data-part~='event'][data-id='#{here.id}'] a", text: "B-CAL-1")
    |> refute_has("[data-part~='event'][data-id='#{there.id}']")
    |> click_button("Next")
    |> assert_has("[data-part~='event'][data-id='#{there.id}'] a", text: "B-CAL-2")
    |> refute_has("[data-part~='event'][data-id='#{here.id}']")
  end

  test "a batch of the calendar links to the batch, as a modal", %{conn: conn, admin: admin} do
    day = Date.add(Date.beginning_of_month(Date.utc_today()), 12)
    # One day: one bar, where a longer event has a bar for each week.
    brew(admin, "B-CAL-3", day, 0)

    conn
    |> visit("/batches?view=calendar&f[q][by_number]=B-CAL-3")
    |> click_link("[data-part~='event'][data-place='bar'] a", "B-CAL-3")
    |> assert_has("dialog[open] h1", text: "B-CAL-3")
  end

  defp brew(admin, number, day, days \\ 2),
    do:
      Factory.batch(admin, %{
        batch_number: number,
        brew_date: day,
        package_date: Date.add(day, days)
      })

  test "a bar of the schedule moved by a day reschedules its batch", %{conn: conn} do
    today = Date.utc_today()

    [b | _] =
      batches(
        Ash.Query.filter(
          Batch,
          brew_date >= ^today and brew_date <= ^Date.add(today, 20) and not is_nil(package_date)
        )
      )

    bar = "button[data-part~='bar'][data-id='#{b.id}']"

    conn
    |> visit("/batches?view=schedule")
    |> assert_has(bar)
    |> press(bar, "Shift+ArrowRight")

    assert eventually(fn -> reload_batch(b.id).brew_date == Date.add(b.brew_date, 1) end)
    assert reload_batch(b.id).package_date == Date.add(b.package_date, 1)
  end

  test "the end of a bar of the schedule moved by a day packages its batch a day later",
       %{conn: conn, admin: admin} do
    day = Date.add(Date.utc_today(), 5)
    b = brew(admin, "B-GANTT-1", day, 3)
    bar = "button[data-part~='bar'][data-id='#{b.id}']"

    conn
    |> visit("/batches?view=schedule&f[q][by_number]=B-GANTT-1")
    |> assert_has(bar)
    |> press(bar, "Alt+ArrowRight")

    assert eventually(fn -> reload_batch(b.id).package_date == Date.add(day, 4) end)
    assert reload_batch(b.id).brew_date == day
  end

  test "a batch of the calendar dragged to the next day moves its brew and its packaging",
       %{conn: conn, admin: admin} do
    day = Date.add(Date.beginning_of_month(Date.utc_today()), 12)
    b = brew(admin, "B-CAL-MOVE", day, 0)
    next = Date.to_iso8601(Date.add(day, 1))

    conn
    |> visit("/batches?view=calendar&f[q][by_number]=B-CAL-MOVE")
    |> assert_has("[data-part~='event'][data-id='#{b.id}'] a", text: "B-CAL-MOVE")
    |> mouse_drag(
      "[data-part~='event'][data-place='bar'][data-id='#{b.id}']",
      "[data-part~='day'][data-day='#{next}'] [data-part~='day-button']",
      fn conn ->
        # Before the drop: a dashed ghost of the bar on the day under the
        # pointer, in the week's bars, and no outline on the day.
        conn
        |> assert_has("[data-part~='preview'][data-place='bar'][data-on][style*='--_span: 1;']")
        |> refute_has("[data-part~='day'][data-preview]")
      end
    )

    assert eventually(fn -> reload_batch(b.id).brew_date == Date.add(day, 1) end)
    assert reload_batch(b.id).package_date == Date.add(day, 1)
  end

  # A drag with the mouse, by steps, from the middle of `from` to the middle
  # of `to`; `before_drop` checks the page while the button is still down.
  defp mouse_drag(conn, from, to, before_drop \\ & &1) do
    [{x1, y1}, {x2, y2}] = Enum.map([from, to], &center(conn, &1))
    page = conn.page_id
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1, y: y1, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_down(page, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1 + 3, y: y1 + 2, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x2, y: y2, steps: 12, timeout: 5000)
    conn = before_drop.(conn)
    {:ok, _} = PlaywrightEx.Page.mouse_up(page, timeout: 5000)
    conn
  end

  defp center(conn, selector) do
    {:ok, %{"x" => x, "y" => y}} =
      PlaywrightEx.Frame.evaluate(conn.frame_id,
        expression:
          "s => { const b = document.querySelector(s).getBoundingClientRect(); return {x: b.x + b.width / 2, y: b.y + b.height / 2}; }",
        is_function: true,
        arg: selector,
        timeout: 5000
      )

    {x, y}
  end

  # Holds the page's calls of an action (its AshTypescript name) until
  # `release/1`, as on a slow line: what the page shows meanwhile is the
  # optimistic state.
  defp hold(conn, action) do
    evaluate(conn, """
    (() => {
      const send = window.fetch.bind(window);
      window.__held = [];
      window.fetch = (input, init) =>
        typeof init?.body === 'string' && init.body.includes('"action":"#{action}"')
          ? new Promise((resolve) => window.__held.push(() => resolve(send(input, init))))
          : send(input, init);
    })()
    """)
  end

  defp release(conn), do: evaluate(conn, "window.__held.splice(0).forEach((go) => go())")

  test "while `schedule` runs, a moved bar and a dragged batch stay where the user put them",
       %{conn: conn, admin: admin} do
    day = Date.add(Date.beginning_of_month(Date.utc_today()), 12)
    b = brew(admin, "B-HOLD-1", day, 2)
    bar = "button[data-part~='bar'][data-id='#{b.id}']"
    later = Date.to_iso8601(Date.add(day, 1))

    conn =
      conn
      |> visit("/batches?view=schedule&f[q][by_number]=B-HOLD-1")
      |> assert_has(bar)
      |> hold("batch_schedule")
      |> press(bar, "Shift+ArrowRight")
      |> assert_has("#{bar}[data-start='#{later}']")

    # The action has not answered: the bar keeps its new day.
    Process.sleep(1000)
    assert reload_batch(b.id).brew_date == day
    conn = assert_has(conn, "#{bar}[data-start='#{later}']")

    release(conn)
    assert eventually(fn -> reload_batch(b.id).brew_date == Date.add(day, 1) end)
    conn = assert_has(conn, "#{bar}[data-start='#{later}']")

    # The calendar: the batch dragged a day later stays there.
    event = "[data-part~='event'][data-place='bar'][data-id='#{b.id}']"
    two_later = Date.to_iso8601(Date.add(day, 2))

    conn
    |> visit("/batches?view=calendar&f[q][by_number]=B-HOLD-1")
    |> assert_has("#{event}[data-start='#{later}']")
    |> hold("batch_schedule")
    |> mouse_drag(event, "[data-part~='day'][data-day='#{two_later}'] [data-part~='day-button']")
    |> assert_has("#{event}[data-start='#{two_later}']")
    |> tap(fn _ -> Process.sleep(1000) end)
    |> assert_has("#{event}[data-start='#{two_later}']")
    |> release()

    assert eventually(fn -> reload_batch(b.id).brew_date == Date.add(day, 2) end)
  end

  test "while the move runs, a card stays in the lane that the user put it in", %{conn: conn} do
    [b | _] = batches(Ash.Query.filter(Batch, stage == :planned))
    handle = "button[aria-label='Move #{b.batch_number}']"
    brewing = "section[data-id='brewing'] li[data-id='#{b.id}']"

    conn
    |> visit("/batches?view=board")
    |> assert_has("section[data-id='planned'] li[data-id='#{b.id}']")
    |> hold("batch_move_card")
    |> press(handle, " ")
    |> press(handle, "ArrowRight")
    |> press(handle, " ")
    |> assert_has(brewing)
    |> tap(fn _ -> Process.sleep(1000) end)
    |> assert_has(brewing)
    |> tap(fn _ -> assert reload_batch(b.id).stage == :planned end)
    |> release()
    |> assert_has(brewing)

    assert eventually(fn -> reload_batch(b.id).stage == :brewing end)
  end

  test "the schedule groups the batches by stage", %{conn: conn} do
    today = Date.utc_today()

    [b | _] =
      batches(Ash.Query.filter(Batch, brew_date >= ^today and brew_date <= ^Date.add(today, 20)))

    group = "[data-part~='group'][data-id='#{b.stage}']"

    conn
    |> visit("/batches?view=schedule")
    |> assert_has("#{group} [data-part~='group-toggle']",
      text: Brewery.Production.BatchStage.label(b.stage)
    )
    |> assert_has("#{group} [data-part~='bar'][data-id='#{b.id}']")
  end

  test "the timeline shows the batches on its axis", %{conn: conn} do
    today = Date.utc_today()

    [b | _] =
      batches(Ash.Query.filter(Batch, brew_date >= ^today and brew_date <= ^Date.add(today, 20)))

    conn
    |> visit("/batches?view=timeline")
    |> assert_has("[data-part~='bar'][data-id='#{b.id}']", text: b.batch_number)
  end

  defp cellar(resource, field, value),
    do:
      Ash.read_first!(Ash.Query.filter_input(resource, %{field => %{"eq" => value}}),
        authorize?: false
      )

  test "the cellar's board has the lanes of its stages", %{conn: conn} do
    gasket = cellar(Brewery.Production.CellarTask, "title", "Replace the gasket of KT-1")

    conn
    |> visit("/cellar")
    |> assert_has("section h2", text: "To do")
    |> assert_has("section h2", text: "Done")
    |> assert_has("li", text: "Dry hop FV-2 with Mosaic")
    # A task due two days ago is overdue.
    |> assert_has("li[data-id='#{gasket.id}'] [data-part~='card-meta']", text: "Overdue")
  end

  test "a lane of the cellar shows its limit, and a full one takes no task", %{conn: conn} do
    task = cellar(Brewery.Production.CellarTask, "title", "Order more saison yeast")
    waiting = cellar(Brewery.Production.CellarStage, "name", "Waiting")

    # Waiting has 2 tasks of 2: full. Doing has 2 of 3.
    conn =
      conn
      |> visit("/cellar")
      |> assert_has("section[data-id='#{waiting.id}'][data-full] [data-part~='count']",
        text: "2 / 2"
      )
      |> assert_has("section[data-full]", count: 1)

    # From To do, Right goes to Doing (it has room); Right again passes over
    # Waiting (full) to Done.
    handle = "button[aria-label='Move #{task.title}']"

    conn
    |> press(handle, " ")
    |> press(handle, "ArrowRight")
    |> press(handle, "ArrowRight")
    |> press(handle, " ")
    |> refute_has("section[data-id='#{waiting.id}'] li[data-id='#{task.id}']")

    assert eventually(fn ->
             moved = Ash.get!(Brewery.Production.CellarTask, task.id, authorize?: false)
             Ash.load!(moved, :stage, authorize?: false).stage.name == "Done"
           end)
  end

  test "the cellar's lanes (dynamic) and No lane read 20 tasks at a time, and Load more the next ones",
       %{conn: conn, admin: admin} do
    done = cellar(Brewery.Production.CellarStage, "name", "Done")

    for n <- 1..22,
        do:
          Ash.create!(
            Brewery.Production.CellarTask,
            %{title: "Sweep cellar #{n}", stage_id: done.id},
            actor: admin
          )

    for n <- 1..2,
        do: Ash.create!(Brewery.Production.CellarTask, %{title: "Unsorted #{n}"}, actor: admin)

    total =
      Brewery.Production.CellarTask
      |> Ash.Query.filter(stage_id == ^done.id)
      |> Ash.count!(authorize?: false)

    none =
      Brewery.Production.CellarTask
      |> Ash.Query.filter(is_nil(stage_id))
      |> Ash.count!(authorize?: false)

    lane = "section[data-id='#{done.id}']"

    conn
    |> visit("/cellar")
    |> assert_has("#{lane} li[data-id]", count: 20)
    |> assert_has("#{lane} [data-part~='count']", text: "#{total}")
    |> assert_has("section[data-id='__nil__'] li[data-id]", count: min(none, 20))
    |> click_button("#{lane} [data-part~='more'] button", "Load more")
    |> assert_has("#{lane} li[data-id]", count: min(total, 40))
  end
end
