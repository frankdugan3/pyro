defmodule BreweryWeb.Browser.RealtimeBrowserTest do
  @moduledoc """
  The views that follow the server in headless Chromium, over the demo
  data (`:pm-realtime`): a batch made on the server shows on the calendar, the
  schedule (a Gantt chart) and the timeline, and at the end of its lane on
  the board (`create append`); a category made and renamed on the server
  shows in the tree; a recipe deleted while it is open leaves its page (a
  `:pm-get` with `destroy remove`); and a reading of a tank's probe sends no
  notification (`except` of the tank's `realtime`), where a change of the
  tank shows at once. The board of the batches: a lane of more cards than
  it loads (`per_lane`) loads the next ones, and a lane at its limit
  (`limits` of the static lanes) takes no more.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, IngredientCategory, Tank}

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

    %{conn: conn, admin: admin, recipe: Factory.recipe(admin, %{name: "Realtime Red"})}
  end

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  # A batch of the recipe, brewed on the 12th of this month for two days:
  # inside the month's grid, the schedule and the timeline.
  defp brew(admin, recipe, number) do
    day = Date.add(Date.beginning_of_month(Date.utc_today()), 11)

    Factory.batch(admin, %{
      batch_number: number,
      recipe: recipe,
      brew_date: day,
      package_date: Date.add(day, 2)
    })
  end

  defp lane(id), do: "section[data-part~='lane'][data-id='#{id}']"
  defp card(id), do: "li[data-part~='card'][data-id='#{id}']"

  describe "a batch made on the server" do
    test "shows on the calendar, and goes when it is deleted",
         %{conn: conn, admin: admin, recipe: recipe} do
      conn =
        conn
        |> visit("/batches?view=calendar&f[q][by_number]=B-RT")
        |> assert_has("[role=tab][aria-selected=true]", text: "Calendar")
        |> refute_has("[data-part~='event']", text: "B-RT-1")

      b = brew(admin, recipe, "B-RT-1")
      conn = assert_has(conn, "[data-part~='event'][data-id='#{b.id}']", text: "B-RT-1")

      Ash.destroy!(b, actor: admin)
      refute_has(conn, "[data-part~='event'][data-id='#{b.id}']")
    end

    test "shows on the schedule, in the group of its stage",
         %{conn: conn, admin: admin, recipe: recipe} do
      conn =
        conn
        |> visit("/batches?view=schedule&f[q][by_number]=B-RT")
        |> assert_has("[role=tab][aria-selected=true]", text: "Schedule")

      b = brew(admin, recipe, "B-RT-2")

      conn =
        assert_has(
          conn,
          "[data-part~='group'][data-id='planned'] [data-part~='bar'][data-id='#{b.id}']"
        )

      # Moved on to brewing on the server: its bar follows, into the group of
      # its stage. An update of the stage (the lane of the board) is atomic:
      # the batch goes last in its new lane.
      Ash.update!(b, %{stage: :brewing}, actor: admin)

      assert_has(
        conn,
        "[data-part~='group'][data-id='brewing'] [data-part~='bar'][data-id='#{b.id}']"
      )
    end

    test "shows on the timeline", %{conn: conn, admin: admin, recipe: recipe} do
      conn =
        conn
        |> visit("/batches?view=timeline&f[q][by_number]=B-RT")
        |> assert_has("[role=tab][aria-selected=true]", text: "Timeline")

      b = brew(admin, recipe, "B-RT-3")
      assert_has(conn, "[data-part~='bar'][data-id='#{b.id}']", text: "B-RT-3")
    end

    test "comes last in its lane of the board (`create append`)",
         %{conn: conn, admin: admin, recipe: recipe} do
      conn =
        conn
        |> visit("/batches?view=board")
        |> assert_has("#{lane("planned")} li[data-part~='card']")

      b = Factory.batch(admin, %{batch_number: "B-RT-4", recipe: recipe})

      assert_has(conn, "#{lane("planned")} li[data-part~='card']:last-child[data-id='#{b.id}']",
        text: "B-RT-4"
      )
    end
  end

  test "a category made and renamed on the server shows in the tree", %{conn: conn, admin: admin} do
    fruit = "[role=treegrid] [data-part~=item]"

    conn =
      conn
      |> visit("/ingredient-categories")
      |> assert_has(fruit, text: "Hops")
      |> refute_has(fruit, text: "Fruit")

    category = Ash.create!(IngredientCategory, %{name: "Fruit"}, actor: admin)
    conn = assert_has(conn, "#{fruit}[data-id='#{category.id}']", text: "Fruit")

    Ash.update!(category, %{name: "Fruit purées"}, actor: admin)
    assert_has(conn, "#{fruit}[data-id='#{category.id}']", text: "Fruit purées")
  end

  test "a recipe deleted while it is open leaves its page (`destroy remove`)",
       %{conn: conn, admin: admin, recipe: recipe} do
    conn =
      conn
      |> visit("/recipes/#{recipe.id}")
      |> assert_has("h1", text: "Realtime Red")

    Ash.destroy!(recipe, actor: admin)

    conn
    |> refute_has("h1", text: "Realtime Red")
    |> refute_has("[role=tab]", text: "Ingredients")
  end

  describe "a tank" do
    setup do
      %{tank: Tank |> Ash.Query.filter(name == "FV-1") |> Ash.read_one!(authorize?: false)}
    end

    test "a reading of its probe sends no notification; a change of it shows at once",
         %{conn: conn, admin: admin, tank: tank} do
      BreweryWeb.Endpoint.subscribe(PyroManiac.Realtime.topic(Tank, "*"))

      conn =
        conn
        |> visit("/tanks/#{tank.id}")
        |> assert_has("h1", text: "FV-1")
        |> assert_has("[data-part=temperature]", text: "19.5 °C")

      tank
      |> Ash.Changeset.for_update(:record_temperature, %{temperature_c: "21.5"}, actor: admin)
      |> Ash.update!()

      refute_receive %Phoenix.Socket.Broadcast{}, 500
      conn = assert_has(conn, "[data-part=temperature]", text: "19.5 °C")

      # A change that the team makes: at once, with the latest reading.
      tank
      |> Ash.Changeset.for_update(:start_cleaning, %{}, actor: admin)
      |> Ash.update!()

      assert_receive %Phoenix.Socket.Broadcast{}, 2000

      conn
      |> assert_has(".pyro-badge", text: "Cleaning")
      |> visit("/tanks/#{tank.id}")
      |> assert_has("[data-part=temperature]", text: "21.5 °C")
    end
  end

  describe "the board of the batches" do
    test "a lane of more cards than it loads shows the next ones on demand", %{conn: conn} do
      complete = Batch |> Ash.Query.filter(stage == :complete) |> Ash.count!(authorize?: false)
      assert complete > 25

      conn
      |> visit("/batches?view=board")
      |> assert_has("#{lane("complete")} [data-part~='count']", text: "#{complete}")
      |> assert_has("#{lane("complete")} li[data-part~='card']", count: 25)
      |> click_button("#{lane("complete")} button", "Load more")
      |> assert_has("#{lane("complete")} li[data-part~='card']", count: min(complete, 50))
    end

    test "Brewing takes two batches at a time: a full lane takes no more", %{conn: conn} do
      brewing = Batch |> Ash.Query.filter(stage == :brewing) |> Ash.count!(authorize?: false)
      assert brewing < 2

      [first, second | _] =
        Batch
        |> Ash.Query.filter(stage == :planned)
        |> Ash.Query.sort(kanban_priority: :asc)
        |> Ash.read!(authorize?: false)

      move = fn conn, b ->
        handle = "button[aria-label='Move #{b.batch_number}']"

        conn
        |> press(handle, " ")
        |> press(handle, "ArrowRight")
        |> press(handle, " ")
      end

      conn =
        conn
        |> visit("/batches?view=board")
        |> assert_has("#{lane("brewing")} [data-part~='count']", text: "#{brewing} / 2")
        |> move.(first)
        |> assert_has("#{lane("brewing")} #{card(first.id)}")

      conn =
        if brewing == 0,
          do: conn |> move.(second) |> assert_has("#{lane("brewing")} #{card(second.id)}"),
          else: conn

      assert eventually(fn ->
               Batch |> Ash.Query.filter(stage == :brewing) |> Ash.count!(authorize?: false) == 2
             end)

      # Full: Right passes over Brewing to Fermenting.
      [third | _] =
        Batch
        |> Ash.Query.filter(stage == :planned)
        |> Ash.Query.sort(kanban_priority: :asc)
        |> Ash.read!(authorize?: false)

      conn
      |> assert_has("#{lane("brewing")}[data-full] [data-part~='count']", text: "2 / 2")
      |> move.(third)
      |> refute_has("#{lane("brewing")} #{card(third.id)}")

      assert eventually(fn ->
               Ash.get!(Batch, third.id, authorize?: false).stage == :fermenting
             end)
    end
  end
end
