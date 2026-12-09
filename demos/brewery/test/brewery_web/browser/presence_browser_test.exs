defmodule BreweryWeb.Browser.PresenceBrowserTest do
  @moduledoc """
  Presence in two browsers, signed in as two users (the admin and Ana
  Brewer), as the users see it: a card that Ana drags with the pointer on
  the cellar's boards and on the batches' board shows her initials and
  "Moving" in the admin's browser, until she drops it, and nobody else
  moves it meanwhile; so do a lane (with the place where it would drop), a
  task on the schedule and a bar of the day plan (with the place where it
  would go); a record that Ana
  has open as a modal shows her avatar on its row, card or event; and each
  page shows who else looks at it.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test test/brewery_web/browser/presence_browser_test.exs --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, CellarStage, CellarTask}
  alias PhoenixTest.Playwright

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} = context do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    %{conn: sign_in(conn, seeded("admin@brewery.test")), context: context}
  end

  defp seeded(email) do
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

  # Ana's browser (or another user's): its own context and page.
  defp ana(context, email \\ "brewer@brewery.test") do
    config = context |> Map.take(Playwright.Config.setup_keys()) |> Playwright.Config.validate!()
    config |> PhoenixTest.Playwright.Case.new_session(context) |> sign_in(seeded(email))
  end

  defp stage(name),
    do: CellarStage |> Ash.Query.filter(name == ^name) |> Ash.read_one!(authorize?: false)

  defp stage_names do
    CellarStage
    |> Ash.Query.sort(position: :asc)
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.name)
  end

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  defp task(title) do
    CellarTask
    |> Ash.Query.filter(title == ^title)
    |> Ash.Query.load([:stage, :assignee])
    |> Ash.read_one!(authorize?: false)
  end

  defp lane(id), do: "section[data-part~='lane'][data-id='#{id}']"
  defp card(id), do: "li[data-part~='card'][data-id='#{id}']"

  defp center(conn, selector) do
    {:ok, %{"x" => x, "y" => y}} =
      PlaywrightEx.Frame.evaluate(conn.frame_id,
        expression:
          "s => { const el = document.querySelector(s); el.scrollIntoView({block: 'center'}); const b = el.getBoundingClientRect(); return {x: b.x + b.width / 2, y: b.y + Math.min(b.height / 2, 24)}; }",
        is_function: true,
        arg: selector,
        timeout: 5000
      )

    {x, y}
  end

  # Picks a card up with the pointer and carries it over `to` (moved by `dx`
  # and `dy`), without the drop: the drag is under way.
  defp drag_start(conn, from, to, dx \\ 0, dy \\ 0) do
    Process.sleep(500)
    {x1, y1} = center(conn, from)
    page = conn.page_id
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1, y: y1, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_down(page, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1 + 6, y: y1 + 4, steps: 3, timeout: 5000)
    {x2, y2} = center(conn, to)

    {:ok, _} =
      PlaywrightEx.Page.mouse_move(page, x: x2 + dx, y: y2 + dy, steps: 10, timeout: 5000)

    conn
  end

  defp drag_end(conn) do
    {:ok, _} = PlaywrightEx.Page.mouse_up(conn.page_id, timeout: 5000)
    conn
  end

  @moving_initials "[data-moving] [data-part~='mover-initials']"
  @viewing "[role=img][aria-label='Viewing: Ana Brewer']"

  describe "a card that Ana drags with the pointer" do
    test "on the cellar's board", %{conn: conn, context: context} do
      yeast = task("Order more saison yeast")
      doing = stage("Doing")

      conn = conn |> visit("/cellar") |> assert_has(card(yeast.id))
      ana = context |> ana() |> visit("/cellar") |> assert_has(card(yeast.id))

      ana =
        drag_start(
          ana,
          "#{card(yeast.id)} [data-part~='card-meta']",
          "#{lane(doing.id)} [data-part~='cards']"
        )

      conn =
        conn
        |> assert_has("#{card(yeast.id)}#{@moving_initials}", text: "AB")
        |> assert_has("#{card(yeast.id)} [data-part~='mover-label']", text: "Moving")
        # Nobody else moves it until Ana drops it.
        |> assert_has("#{card(yeast.id)} [data-part~='handle'][aria-disabled='true']")
        |> screenshot("presence-cellar-admin.png")

      screenshot(ana, "presence-cellar-ana.png")
      drag_end(ana)

      conn
      |> refute_has("#{card(yeast.id)}[data-moving]")
      |> refute_has("#{card(yeast.id)} [aria-disabled='true']")
    end

    test "on the cellar's board by assignee", %{conn: conn, context: context} do
      dry = task("Dry hop FV-2 with Mosaic")
      doing = stage("Doing")

      conn = conn |> visit("/cellar?view=assignees") |> assert_has(card(dry.id))
      ana = context |> ana() |> visit("/cellar?view=assignees") |> assert_has(card(dry.id))

      ana =
        drag_start(
          ana,
          "#{card(dry.id)} [data-part~='card-meta']",
          "#{lane(doing.id)}[data-row='#{dry.assignee_id}'] [data-part~='cards']"
        )

      conn =
        conn
        |> assert_has("#{card(dry.id)}#{@moving_initials}", text: "AB")
        |> screenshot("presence-cellar-assignees-admin.png")

      drag_end(ana)
      refute_has(conn, "#{card(dry.id)}[data-moving]")
    end

    test "on the batches' board", %{conn: conn, context: context} do
      [b | _] =
        Batch
        |> Ash.Query.filter(stage == :planned)
        |> Ash.Query.sort(kanban_priority: :asc)
        |> Ash.read!(authorize?: false)

      conn = conn |> visit("/batches?view=board") |> assert_has(card(b.id))
      ana = context |> ana() |> visit("/batches?view=board") |> assert_has(card(b.id))

      ana = drag_start(ana, "#{card(b.id)} a", "#{lane("brewing")} [data-part~='cards']")

      conn =
        conn
        |> assert_has("#{card(b.id)}#{@moving_initials}", text: "AB")
        |> assert_has("#{card(b.id)} [data-part~='mover-label']", text: "Moving")
        |> screenshot("presence-batches-admin.png")

      screenshot(ana, "presence-batches-ana.png")
      drag_end(ana)
      refute_has(conn, "#{card(b.id)}[data-moving]")
    end
  end

  describe "a lane that another user drags with the pointer" do
    test "on the cellar's board: their initials and Moving on the lane, then its new place",
         %{conn: conn, context: context} do
      doing = stage("Doing")
      waiting = stage("Waiting")

      conn = conn |> visit("/cellar") |> assert_has(lane(doing.id))
      # Morgan (a manager) may move the lanes.
      morgan =
        context |> ana("manager@brewery.test") |> visit("/cellar") |> assert_has(lane(doing.id))

      morgan =
        drag_start(
          morgan,
          "#{lane(doing.id)} [data-part~='lane-title']",
          "#{lane(waiting.id)} [data-part~='lane-title']",
          # The right half of Waiting: after it.
          110
        )

      conn =
        conn
        |> assert_has("#{lane(doing.id)}[data-moving] [data-part~='lane-mover-initials']",
          text: "MR"
        )
        |> assert_has("#{lane(doing.id)} [data-part~='lane-mover-label']", text: "Moving")
        # Where it would drop: after Waiting, that is before Done.
        |> assert_has("#{lane(stage("Done").id)}[data-remote-lane='before']")
        # Nobody else moves it until Morgan drops it.
        |> assert_has("#{lane(doing.id)} [data-part~='lane-handle'][aria-disabled='true']")
        |> screenshot("presence-lane-admin.png")

      screenshot(morgan, "presence-lane-morgan.png")
      drag_end(morgan)

      conn =
        conn
        |> refute_has("#{lane(doing.id)}[data-moving]")
        |> refute_has("[data-remote-lane]")

      assert eventually(fn -> stage_names() == ["To do", "Waiting", "Doing", "Done"] end)

      # The admin's board follows the new order.
      assert_has(conn, "#{lane(waiting.id)} + #{lane(doing.id)}")
    end
  end

  # A day of this week that is not its last (Sunday): the schedule loads
  # the days that it shows up to the start of the last one.
  defp day do
    today = Date.utc_today()
    if Date.day_of_week(today) == 7, do: Date.add(today, -1), else: today
  end

  # A time of `day/0`, or of `days` before it.
  defp berlin(time, days \\ 0),
    do:
      day()
      |> Date.add(-days)
      |> DateTime.new!(time, "Europe/Berlin", Tz.TimeZoneDatabase)
      |> DateTime.shift_zone!("Etc/UTC", Tz.TimeZoneDatabase)

  defp hours(title, starts, ends) do
    Ash.create!(
      CellarTask,
      %{title: title, due_on: day(), starts_at: starts, ends_at: ends},
      actor: seeded("admin@brewery.test")
    )
  end

  defp starts_at(id), do: Ash.get!(CellarTask, id, authorize?: false).starts_at

  describe "a task that Ana drags in the hours" do
    test "on the schedule: her initials, where it would go, and nobody else moves it",
         %{conn: conn, context: context} do
      mash = hours("Mash in B-PRES-1", berlin(~T[09:00:00]), berlin(~T[11:00:00]))
      event = "[data-part~='event'][data-place='timed'][data-id='#{mash.id}']"

      conn = conn |> visit("/cellar?view=schedule") |> click_button("Week") |> assert_has(event)

      ana =
        context
        |> ana()
        |> visit("/cellar?view=schedule")
        |> click_button("Week")
        |> assert_has(event)

      # Two hours or so later in the day.
      ana = drag_start(ana, event, event, 0, 120)

      conn =
        conn
        # Her initials and Moving on the event, her name as their tip.
        |> assert_has("#{event}[data-moving='AB'] [data-part~='mover-initials']", text: "AB")
        |> assert_has("#{event} [data-part~='mover'][title='Ana Brewer']")
        |> assert_has("#{event} [data-part~='mover-label']", text: "Moving")
        # Where it would go: her ghost of the event in the hours, and no
        # outline on the days.
        |> assert_has(
          "[data-part~='remote-preview'][data-place='timed'][data-id='#{mash.id}'][title='Ana Brewer']",
          text: "AB"
        )
        |> refute_has("[data-part~='column'][data-remote], [data-part~='day'][data-remote]")
        |> screenshot("presence-schedule-admin.png")

      # Ana's own ghost: dashed in the shape of the event, at its new time.
      ana = assert_has(ana, "[data-part~='preview'][data-place='timed'][data-on]")
      screenshot(ana, "presence-schedule-ana.png")

      # The admin's keys do not move it while Ana does.
      conn = press(conn, "#{event} a", "Shift+ArrowDown")
      Process.sleep(500)
      assert DateTime.compare(starts_at(mash.id), berlin(~T[09:00:00])) == :eq

      drag_end(ana)

      # Ana's move goes through; the admin may move it again.
      conn
      |> refute_has("#{event}[data-moving]")
      |> refute_has("[data-part~='remote-preview']")

      assert eventually(fn ->
               DateTime.compare(starts_at(mash.id), berlin(~T[09:00:00])) == :gt
             end)
    end

    test "on the day plan: her initials, where it would go, and nobody else moves it",
         %{conn: conn, context: context} do
      # Three days long: wide enough to take by its middle, not by a handle.
      lauter = hours("Lauter B-PRES-2", berlin(~T[11:15:00], 3), berlin(~T[12:30:00]))
      bar = "button[data-part~='bar'][data-id='#{lauter.id}']"

      conn = conn |> visit("/cellar?view=day_plan") |> assert_has(bar) |> click_button("Days")
      ana = context |> ana() |> visit("/cellar?view=day_plan") |> assert_has(bar)
      ana = click_button(ana, "Days")

      # The bar ends at the end of the chart: a few days earlier.
      ana = drag_start(ana, bar, bar, -120)

      conn =
        conn
        |> assert_has("#{bar}[data-moving] [data-part~='mover-initials']", text: "AB")
        |> assert_has("#{bar} [data-part~='mover-label']", text: "Moving")
        |> assert_has("[data-part~='remote-ghost'][data-id='#{lauter.id}']")
        |> screenshot("presence-day-plan-admin.png")

      screenshot(ana, "presence-day-plan-ana.png")

      conn = press(conn, bar, "Shift+ArrowRight")
      Process.sleep(500)
      assert DateTime.compare(starts_at(lauter.id), berlin(~T[11:15:00], 3)) == :eq

      drag_end(ana)

      # Ana's move goes through; the admin may move it again.
      conn
      |> refute_has("#{bar}[data-moving]")
      |> refute_has("[data-part~='remote-ghost']")

      assert eventually(fn ->
               DateTime.compare(starts_at(lauter.id), berlin(~T[11:15:00], 3)) == :lt
             end)
    end
  end

  describe "the users on a page" do
    @header "[data-part~='meta'] [role=img][aria-label='Viewing: Ana Brewer']"

    test "each page shows who else has it open, on any of its tabs", %{
      conn: conn,
      context: context
    } do
      ana = context |> ana() |> visit("/batches?view=board") |> assert_has("h1", text: "Batches")

      conn =
        conn
        |> visit("/batches")
        |> assert_has(@header)
        |> screenshot("presence-page-admin.png")

      screenshot(ana, "presence-page-ana.png")

      for {path, title} <- [
            {"/cellar", "Cellar"},
            {"/recipes", "Recipes"},
            {"/shipments", "Shipments"},
            {"/quality-tests", "Quality tests"},
            {"/today", "Today"},
            {"/", "Dashboard"},
            {"/reports", "Reports"},
            {"/ingredients", "Ingredients"}
          ],
          reduce: {ana, conn} do
        {ana, conn} ->
          ana = ana |> visit(path) |> assert_has("h1", text: title)
          conn = conn |> visit(path) |> assert_has("h1", text: title) |> assert_has(@header)
          {ana, conn}
      end

      # Ana is on the ingredients now: the batches show nobody else.
      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      |> refute_has(@header)
    end
  end

  describe "a record that Ana has open as a modal" do
    test "shows on its row and on its card", %{conn: conn, context: context} do
      b =
        Batch
        |> Ash.Query.filter(batch_number == "B-2026-040")
        |> Ash.read_one!(authorize?: false)

      conn = conn |> visit("/batches") |> assert_has("tr[data-id='#{b.id}']")

      ana =
        context
        |> ana()
        |> visit("/batches")
        |> click_link("tr[data-id='#{b.id}'] a", b.batch_number)
        |> assert_has("dialog[open] h1", text: b.batch_number)

      conn =
        conn
        |> assert_has("tr[data-id='#{b.id}'] #{@viewing}")
        |> screenshot("presence-modal-admin.png")

      screenshot(ana, "presence-modal-ana.png")

      conn
      |> visit("/batches?view=board")
      |> assert_has("#{card(b.id)} #{@viewing}")

      # Ana closes the modal: she is on the batch no more (she stays on the
      # page: the header still shows her).
      press(ana, "dialog[open]", "Escape")

      conn
      |> refute_has("#{card(b.id)} #{@viewing}")
      |> assert_has("[data-part~='meta'] #{@viewing}")
    end
  end
end
