defmodule BreweryWeb.Browser.ScheduleBrowserTest do
  @moduledoc """
  The hours of the cellar in headless Chromium: the schedule (a Calendar
  over the tasks' `starts_at` and `ends_at`) places a task at its time in
  the week and the day views, and Shift and an arrow move it by its step
  (15 minutes), to a multiple of the step; the day plan (a Gantt chart in
  the brewery's time zone, `Europe/Berlin`, with a step of 15 minutes)
  shows the hours in its day zoom, and a bar moved or resized by a step
  reschedules its task (`schedule`). A German user reads the moves in
  German, at the times of Berlin.

      mise run test:browser-assets
      mise run test:browser -- test/brewery_web/browser/schedule_browser_test.exs
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.CellarTask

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

  # The user's language and time zone, as Preferences keeps them.
  defp prefer(admin, values),
    do:
      Ash.create!(Brewery.Accounts.UserPreferences, %{values: values},
        action: :save,
        actor: admin
      )

  # Today in Berlin, the page's time zone in these tests.
  defp today, do: "Europe/Berlin" |> DateTime.now!(Tz.TimeZoneDatabase) |> DateTime.to_date()

  # A day of this week that is not its last (Sunday): the schedule loads
  # the days that it shows up to the start of the last one.
  defp day do
    today = today()
    if Date.day_of_week(today) == 7, do: Date.add(today, -1), else: today
  end

  # The Day view opens on today; on a Sunday, `day/0` is the Saturday before.
  defp to_day(session) do
    if day() == today(),
      do: session,
      else: PhoenixTest.Playwright.click_button(session, nil, "Previous", exact: true)
  end

  defp berlin(day, time),
    do:
      day
      |> DateTime.new!(time, "Europe/Berlin", Tz.TimeZoneDatabase)
      |> DateTime.shift_zone!("Etc/UTC", Tz.TimeZoneDatabase)

  defp task(admin, title, starts, ends) do
    Ash.create!(
      CellarTask,
      %{
        title: title,
        due_on: day(),
        starts_at: berlin(day(), starts),
        ends_at: berlin(day(), ends)
      },
      actor: admin
    )
  end

  defp reload_task(id), do: Ash.get!(CellarTask, id, authorize?: false)

  # Waits for the server to have a change that the browser made.
  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() ->
        true

      tries == 0 ->
        false

      true ->
        Process.sleep(100)
        eventually(fun, tries - 1)
    end
  end

  test "the week of the schedule places a task at its hour, and a step moves it to the next quarter hour",
       %{conn: conn, admin: admin} do
    prefer(admin, %{"pyro-time-zone" => "Europe/Berlin"})
    mash = task(admin, "Mash in B-SCHED-1", ~T[09:07:00], ~T[11:07:00])
    event = "[data-part~='event'][data-place='timed'][data-id='#{mash.id}']"

    conn
    |> visit("/cellar?view=schedule")
    |> click_button("Week")
    |> assert_has("[data-part~='column'][data-day='#{day()}'] #{event}",
      text: "Mash in B-SCHED-1"
    )
    |> assert_has(event, text: "9:07")
    |> press("#{event} a", "Shift+ArrowDown")
    # No outline on the day: the move shows as a ghost of the event.
    |> refute_has("[data-part~='column'][data-preview]")
    # The optimistic move keeps the event's link (the content slot's), so
    # it keeps the focus, and the tip and the ghost stay with it.
    |> assert_has("#{event} a:focus", text: "Mash in B-SCHED-1")
    |> assert_has("[data-part~='tip']:popover-open")
    |> assert_has("[data-part~='preview'][data-place='timed'][data-day='#{day()}'][data-on]")

    # 9:07 moves down to 9:15, the next multiple of 15; it keeps its length.
    assert eventually(fn ->
             DateTime.compare(reload_task(mash.id).starts_at, berlin(day(), ~T[09:15:00])) == :eq
           end)

    assert DateTime.compare(reload_task(mash.id).ends_at, berlin(day(), ~T[11:15:00])) == :eq
  end

  test "the day of the schedule shows the brew day hour by hour, and a task moved a day later keeps its hours",
       %{conn: conn, admin: admin} do
    prefer(admin, %{"pyro-time-zone" => "Europe/Berlin"})
    boil = task(admin, "Boil B-SCHED-2", ~T[12:30:00], ~T[13:45:00])
    event = "[data-part~='event'][data-place='timed'][data-id='#{boil.id}']"

    conn
    |> visit("/cellar?view=schedule")
    |> click_button("Week")
    |> assert_has(event)
    |> PhoenixTest.Playwright.click_button(nil, "Day", exact: true)
    |> to_day()
    |> assert_has("[data-part~='column'][data-day='#{day()}']", count: 1)
    |> press("#{event} a", "Shift+ArrowRight")

    next = Date.add(day(), 1)

    assert eventually(fn ->
             DateTime.compare(reload_task(boil.id).starts_at, berlin(next, ~T[12:30:00])) == :eq
           end)

    assert DateTime.compare(reload_task(boil.id).ends_at, berlin(next, ~T[13:45:00])) == :eq
  end

  test "the day plan zooms to the hours, and a bar moves and resizes by a quarter hour",
       %{conn: conn, admin: admin} do
    lauter = task(admin, "Lauter B-SCHED-3", ~T[11:15:00], ~T[12:30:00])
    bar = "button[data-part~='bar'][data-id='#{lauter.id}']"

    conn =
      conn
      |> visit("/cellar?view=day_plan")
      |> assert_has(bar)
      |> click_button("Days")
      |> assert_has("[aria-pressed=true]", text: "Days")
      |> press(bar, "Shift+ArrowRight")

    assert eventually(fn ->
             DateTime.compare(reload_task(lauter.id).starts_at, berlin(day(), ~T[11:30:00])) ==
               :eq
           end)

    assert DateTime.compare(reload_task(lauter.id).ends_at, berlin(day(), ~T[12:45:00])) == :eq

    press(conn, bar, "Alt+ArrowRight")

    assert eventually(fn ->
             DateTime.compare(reload_task(lauter.id).ends_at, berlin(day(), ~T[13:00:00])) == :eq
           end)

    assert DateTime.compare(reload_task(lauter.id).starts_at, berlin(day(), ~T[11:30:00])) == :eq
  end

  test "in German, the day plan reads a move out at the time of Berlin, whatever the user's zone",
       %{conn: conn, admin: admin} do
    # The user is in New York; the day plan shows the brewery's hours.
    prefer(admin, %{"pyro-locale" => "de", "pyro-time-zone" => "America/New_York"})
    whirlpool = task(admin, "Whirlpool B-SCHED-4", ~T[13:45:00], ~T[14:15:00])
    bar = "button[data-part~='bar'][data-id='#{whirlpool.id}']"

    conn
    |> visit("/cellar?view=day_plan")
    |> assert_has(bar)
    |> click_button("Tage")
    |> press(bar, "Shift+ArrowRight")
    |> assert_has("[data-part~='status']", text: "Whirlpool B-SCHED-4")
    |> assert_has("[data-part~='status']", text: "14:00")
    |> assert_has("[data-part~='status']", text: "Verschoben")

    assert eventually(fn ->
             DateTime.compare(reload_task(whirlpool.id).starts_at, berlin(day(), ~T[14:00:00])) ==
               :eq
           end)
  end

  test "in German, the schedule reads a move out in German", %{conn: conn, admin: admin} do
    prefer(admin, %{"pyro-locale" => "de", "pyro-time-zone" => "Europe/Berlin"})
    transfer = task(admin, "Umschlauchen B-SCHED-5", ~T[14:15:00], ~T[15:00:00])
    event = "[data-part~='event'][data-place='timed'][data-id='#{transfer.id}']"

    conn
    |> visit("/cellar?view=schedule")
    |> click_button("Woche")
    |> assert_has(event, text: "14:15")
    |> press("#{event} a", "Shift+ArrowDown")
    |> assert_has("[data-part~='status']", text: "14:30")
    |> assert_has("[data-part~='status']", text: "Verschoben")

    assert eventually(fn ->
             DateTime.compare(reload_task(transfer.id).starts_at, berlin(day(), ~T[14:30:00])) ==
               :eq
           end)
  end
end
