defmodule BreweryWeb.Browser.KanbanBrowserTest do
  @moduledoc """
  The boards of the batches and of the cellar in headless Chromium, over
  the demo data: cards moved by the pointer (from anywhere on the card, its
  link too) and by the keyboard, in a lane, across lanes and across the
  rows of the swimlanes, and refused by a full lane; the click after a drop
  is the user's again; the lanes of the cellar added, renamed, moved and
  deleted on the board; and two sessions: who moves a card (`moving`), who
  is on a record (on every view of the batches and the cellar, the lists of
  recipes and quality tests, Today and the dashboard), and a task
  open in one session that follows a change of it (`:pm-realtime` on a
  `:pm-get`).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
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
    admin = seeded("admin@brewery.test")
    %{conn: sign_in(conn, admin), admin: admin, context: context}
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

  # A second browser (its own context and page), signed in as `email`.
  defp other_session(context, email) do
    config = context |> Map.take(Playwright.Config.setup_keys()) |> Playwright.Config.validate!()
    config |> PhoenixTest.Playwright.Case.new_session(context) |> sign_in(seeded(email))
  end

  # Waits for the server to have a change that the browser made.
  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  defp planned do
    Batch
    |> Ash.Query.filter(stage == :planned)
    |> Ash.Query.sort(kanban_priority: :asc)
    |> Ash.read!(authorize?: false)
  end

  defp task(title) do
    CellarTask
    |> Ash.Query.filter(title == ^title)
    |> Ash.Query.load([:stage, :assignee])
    |> Ash.read_one!(authorize?: false)
  end

  defp stage(name),
    do: CellarStage |> Ash.Query.filter(name == ^name) |> Ash.read_one!(authorize?: false)

  defp stage_names do
    CellarStage
    |> Ash.Query.sort(position: :asc)
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.name)
  end

  # A drag with the mouse, by steps, as a hand does it: from the middle of
  # `from` (or its top part) to the middle of `to`. The top of `to` scrolls
  # into the window first when it is near an edge (where a drag scrolls) or
  # out of it, as for a lane of another row.
  defp mouse_drag(conn, from, to) do
    settled(conn, from, to)

    {:ok, _} =
      PlaywrightEx.Frame.evaluate(conn.frame_id,
        expression: """
        s => {
          const el = document.querySelector(s);
          const top = el.getBoundingClientRect().top;
          if (top > 120 && top < innerHeight - 160) return;
          const by = top - innerHeight * 0.4;
          let node = el.parentElement;
          while (node && !(/auto|scroll/.test(getComputedStyle(node).overflowY) && node.scrollHeight > node.clientHeight)) node = node.parentElement;
          node ? node.scrollBy(0, by) : window.scrollBy(0, by);
        }
        """,
        is_function: true,
        arg: to,
        timeout: 5000
      )

    {{x1, y1}, {x2, y2}} = settled(conn, from, to)
    page = conn.page_id
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1, y: y1, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_down(page, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x1 + 3, y: y1 + 2, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_move(page, x: x2, y: y2, steps: 12, timeout: 5000)
    {:ok, _} = PlaywrightEx.Page.mouse_up(page, timeout: 5000)
    conn
  end

  # The centers of `from` and `to` once the board stops moving (the rows
  # and the avatars of the presence come after the cards).
  defp settled(conn, from, to, tries \\ 20) do
    first = {center(conn, from), center(conn, to)}
    Process.sleep(150)

    if first == {center(conn, from), center(conn, to)} or tries == 0,
      do: first,
      else: settled(conn, from, to, tries - 1)
  end

  defp center(conn, selector) do
    {:ok, %{"x" => x, "y" => y}} =
      PlaywrightEx.Frame.evaluate(conn.frame_id,
        expression:
          "s => { const b = document.querySelector(s).getBoundingClientRect(); return {x: b.x + b.width / 2, y: b.y + Math.min(b.height / 2, 24)}; }",
        is_function: true,
        arg: selector,
        timeout: 5000
      )

    {x, y}
  end

  defp lane(id), do: "section[data-part~='lane'][data-id='#{id}']"
  defp card(id), do: "li[data-part~='card'][data-id='#{id}']"

  describe "moving cards" do
    test "the batches: a card dragged by its link to the next lane, and the click after it is the user's",
         %{conn: conn} do
      [b | _] = planned()

      conn
      |> visit("/batches?view=board")
      |> assert_has("#{lane("planned")} #{card(b.id)}")
      # The press on the batch number (a link) drags the card.
      |> mouse_drag("#{card(b.id)} a", "#{lane("brewing")} [data-part~='cards']")
      |> assert_has("#{lane("brewing")} #{card(b.id)}")
      |> refute_has("dialog[open]")
      |> tap(fn _ ->
        assert eventually(fn -> Ash.get!(Batch, b.id, authorize?: false).stage == :brewing end)
      end)
      # The next click is not swallowed: the Calendar tab opens.
      |> click("[role=tab]", "Calendar")
      |> assert_has("[role=tab][aria-selected=true]", text: "Calendar")
    end

    test "the batches: a press on a card's link without a move opens the batch", %{conn: conn} do
      [b | _] = planned()

      conn
      |> visit("/batches?view=board")
      |> click_link("#{card(b.id)} a", b.batch_number)
      |> assert_has("dialog[open] h1", text: b.batch_number)
    end

    test "the batches: a card moved down its lane by the keyboard keeps its place after a reload",
         %{conn: conn} do
      [first, second | _] = planned()
      handle = "button[aria-label='Move #{first.batch_number}']"

      conn =
        conn
        |> visit("/batches?view=board")
        |> assert_has("#{lane("planned")} li:first-child[data-id='#{first.id}']")
        |> press(handle, " ")
        |> press(handle, "ArrowDown")
        |> press(handle, " ")
        |> assert_has("#{lane("planned")} li:first-child[data-id='#{second.id}']")

      assert eventually(fn ->
               Enum.map(Enum.take(planned(), 2), & &1.id) == [second.id, first.id]
             end)

      conn
      |> reload_page()
      |> assert_has("#{lane("planned")} li:first-child[data-id='#{second.id}']")
      |> assert_has("#{lane("planned")} li:nth-child(2)[data-id='#{first.id}']")
    end

    test "the cellar: a task dragged to another lane, and a full lane takes none", %{conn: conn} do
      yeast = task("Order more saison yeast")
      doing = stage("Doing")
      waiting = stage("Waiting")

      conn =
        conn
        |> visit("/cellar")
        |> assert_has("#{lane(waiting.id)}[data-full]")
        |> mouse_drag(
          "#{card(yeast.id)} [data-part~='card-meta']",
          "#{lane(doing.id)} [data-part~='cards']"
        )
        |> assert_has("#{lane(doing.id)} #{card(yeast.id)}")

      assert eventually(fn -> task(yeast.title).stage_id == doing.id end)

      # Waiting is full (2 of 2): a drop on it leaves the task where it was.
      calibrate = task("Calibrate the pH meter")

      conn
      |> mouse_drag(
        "#{card(calibrate.id)} [data-part~='card-meta']",
        "#{lane(waiting.id)} [data-part~='cards']"
      )
      |> refute_has("#{lane(waiting.id)} #{card(calibrate.id)}")

      Process.sleep(300)
      assert task(calibrate.title).stage.name == "To do"
    end

    test "the cellar by assignee: a task moved into another row takes its assignee", %{conn: conn} do
      dry = task("Dry hop FV-2 with Mosaic")
      transfer = task("Transfer B-2026-031 to BT-1")
      doing = stage("Doing")
      cell = "#{lane(doing.id)}[data-row='#{transfer.assignee_id}']"

      conn
      |> visit("/cellar?view=assignees")
      |> assert_has("section[data-part~='row'] #{card(dry.id)}")
      |> mouse_drag("#{card(dry.id)} [data-part~='card-meta']", "#{cell} [data-part~='cards']")
      |> assert_has("#{cell} #{card(dry.id)}")

      assert eventually(fn ->
               moved = task(dry.title)
               moved.stage_id == doing.id and moved.assignee_id == transfer.assignee_id
             end)
    end

    test "the cellar by assignee: Down carries a task into the same lane of the next row",
         %{conn: conn} do
      dry = task("Dry hop FV-2 with Mosaic")
      handle = "button[aria-label='Move #{dry.title}']"

      conn
      |> visit("/cellar?view=assignees")
      |> assert_has("section[data-part~='row'] #{card(dry.id)}")
      |> press(handle, " ")
      |> press(handle, "ArrowDown")
      |> press(handle, " ")
      |> refute_has("section[data-part~='row'][data-id='#{dry.assignee_id}'] #{card(dry.id)}")

      assert eventually(fn ->
               moved = task(dry.title)
               moved.assignee_id != dry.assignee_id and moved.stage_id == dry.stage_id
             end)
    end
  end

  describe "the lanes of the cellar" do
    test "added, renamed, moved and deleted on the board", %{conn: conn} do
      conn =
        conn
        |> visit("/cellar")
        |> assert_has("section h2", text: "To do")
        # Add lane: a name, then Enter.
        |> click_button("Add lane")
        |> type("input[aria-label='Name of the new lane']", "Review")
        |> press("input[aria-label='Name of the new lane']", "Enter")
        |> assert_has("section h2", text: "Review")

      assert eventually(fn -> List.last(stage_names()) == "Review" end)

      # Rename: the lane's menu, then its name in place (selected: the
      # typing replaces it; `fill_in` would blur, which renames too).
      conn =
        conn
        |> click("button[aria-label='Actions for lane Review']")
        |> click("[role=menuitem]", "Rename")
        |> type("input[aria-label='Rename Review']", "Tasting")
        |> press("input[aria-label='Rename Review']", "Enter")
        |> assert_has("section h2", text: "Tasting")

      assert eventually(fn -> List.last(stage_names()) == "Tasting" end)

      # Move: the grip with the keyboard, one lane to the left.
      grip = "button[aria-label='Move lane Tasting']"

      conn =
        conn
        |> press(grip, " ")
        |> press(grip, "ArrowLeft")
        |> press(grip, " ")

      assert eventually(fn ->
               stage_names() == ["To do", "Doing", "Waiting", "Tasting", "Done"]
             end)

      conn =
        conn
        |> reload_page()
        |> assert_has("section[data-part~='lane']:nth-child(4) h2", text: "Tasting")

      # Delete: the lane's menu asks first.
      conn
      |> click("button[aria-label='Actions for lane Tasting']")
      |> click("[role=menuitem]", "Delete lane")
      |> assert_has("dialog[open]", text: "Delete the lane? Its tasks go to No lane.")
      |> click_button("dialog[open] button", "Confirm")
      |> refute_has("section h2", text: "Tasting")

      assert eventually(fn -> "Tasting" not in stage_names() end)
    end
  end

  describe "two sessions" do
    test "a card that another user moves shows their initials and Moving", %{
      conn: conn,
      context: context
    } do
      yeast = task("Order more saison yeast")
      ana = other_session(context, "brewer@brewery.test")

      conn = conn |> visit("/cellar") |> assert_has(card(yeast.id))

      handle = "button[aria-label='Move #{yeast.title}']"

      ana =
        ana
        |> visit("/cellar")
        |> assert_has(card(yeast.id))
        |> press(handle, " ")
        |> press(handle, "ArrowRight")

      conn =
        conn
        |> assert_has("#{card(yeast.id)}[data-moving] [data-part~='mover-initials']", text: "AB")
        |> assert_has("#{card(yeast.id)} [data-part~='mover-label']", text: "Moving")

      # Ana puts it down (Escape): the card is hers no more.
      press(ana, handle, "Escape")
      refute_has(conn, "#{card(yeast.id)}[data-moving]")
    end

    test "another user on a batch shows on each view of the batches", %{
      conn: conn,
      context: context
    } do
      today = Date.utc_today()

      [b | _] =
        Batch
        |> Ash.Query.filter(
          brew_date >= ^today and brew_date <= ^Date.add(today, 20) and not is_nil(package_date)
        )
        |> Ash.Query.sort(:batch_number)
        |> Ash.read!(authorize?: false)

      ana = other_session(context, "brewer@brewery.test")
      ana |> visit("/batches/#{b.id}") |> assert_has("h1", text: b.batch_number)

      avatar = "[role=img][aria-label='Viewing: Ana Brewer']"

      conn
      |> visit("/batches?view=board")
      |> assert_has("#{card(b.id)} #{avatar}")
      |> visit("/batches?view=calendar&f[q][by_number]=#{b.batch_number}")
      |> assert_has("[data-part~='event'][data-id='#{b.id}'] #{avatar}")
      |> visit("/batches?view=schedule")
      |> assert_has(avatar)
      |> visit("/batches?view=timeline")
      |> assert_has(avatar)
      |> visit("/batches?view=by_stage")
      |> assert_has("tr[data-id='#{b.id}'] #{avatar}")
    end

    test "another user on a recipe or a batch shows on the lists of recipes and quality tests, Today and the dashboard",
         %{conn: conn, context: context} do
      recipe =
        Brewery.Production.Recipe
        |> Ash.Query.sort(:name)
        |> Ash.Query.limit(1)
        |> Ash.read_one!(authorize?: false)

      latest =
        Brewery.Production.QualityTest
        |> Ash.Query.sort(tested_at: :desc)
        |> Ash.Query.limit(1)
        |> Ash.Query.load(:batch)
        |> Ash.read_one!(authorize?: false)

      avatar = "[role=img][aria-label='Viewing: Ana Brewer']"
      ana = other_session(context, "brewer@brewery.test")
      ana = ana |> visit("/recipes/#{recipe.id}") |> assert_has("h1", text: recipe.name)

      conn = conn |> visit("/recipes") |> assert_has("tr[data-id='#{recipe.id}'] #{avatar}")

      ana
      |> visit("/batches/#{latest.batch.id}")
      |> assert_has("h1", text: latest.batch.batch_number)

      conn
      |> visit("/quality-tests")
      |> assert_has("tr[data-id='#{latest.id}'] #{avatar}")
      |> visit("/today")
      |> assert_has("tr[data-id='#{latest.id}'] #{avatar}")
      |> visit("/")
      |> assert_has("tr[data-id='#{latest.id}'] #{avatar}")
      |> visit("/recipes")
      |> refute_has(avatar)
    end

    test "a task open in one session shows on the cellar's board and calendar of another, and follows a change",
         %{conn: conn, context: context, admin: admin} do
      yeast = task("Order more saison yeast")
      ana = other_session(context, "brewer@brewery.test")

      ana =
        ana
        |> visit("/cellar")
        |> click_link("#{card(yeast.id)} a", yeast.title)
        |> assert_has("dialog[open] h1", text: yeast.title)

      avatar = "[role=img][aria-label='Viewing: Ana Brewer']"

      conn
      |> visit("/cellar")
      |> assert_has("#{card(yeast.id)} #{avatar}")
      |> visit("/cellar?view=calendar")
      |> assert_has(avatar)

      # The task changes on the server: Ana's open task follows it.
      Ash.update!(yeast, %{title: "Order more Belgian yeast"}, actor: admin)
      assert_has(ana, "dialog[open] h1", text: "Order more Belgian yeast")
    end
  end
end
