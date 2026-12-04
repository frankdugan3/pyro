defmodule BreweryWeb.Browser.BoardsBrowserTest do
  @moduledoc """
  The board and the time views of the batches and the cellar in headless
  Chromium, over the demo data: a card moved to the next lane stays there
  after a reload (`:lanes`); the calendar shows the batches of the shown
  month and reads the next one when the user goes on (`:range`); a bar of
  the schedule moved by a day reschedules its batch (Gantt's `move`
  running `schedule`), and its rows are grouped by stage; the timeline
  shows the batches on its axis; the cellar's board has the lanes of its
  stages, each with its limit, and refuses a task in a full lane; the
  calendar's batches link to the batch.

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
    |> click_link("[data-part~='bar-event-content'] a", "B-CAL-3")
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
end
