defmodule BreweryWeb.Browser.LiveBrowserTest do
  @moduledoc """
  Realtime, presence and the shell in headless Chromium, over the demo
  data: a batch made, changed and deleted on the server shows in the
  batches without a reload (`:pm-realtime`); another user on a batch shows on
  its row and on the batch (`:pm-presence`, the other user joins the channel
  from the test); the menu of `BreweryWeb.Navigation` and its command
  palette (`:pm-navigation` on BreweryWeb.Shell).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO
  import ExUnit.CaptureLog
  import Phoenix.ChannelTest, only: [socket: 3, subscribe_and_join: 4, push: 3]

  alias Brewery.Factory
  alias Brewery.Production.Batch

  require Ash.Query

  @moduletag :playwright
  @endpoint BreweryWeb.Endpoint
  @batch "Brewery.Production.Batch"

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

  defp batch(number) do
    Batch
    |> Ash.Query.filter(batch_number == ^number)
    |> Ash.Query.load(:recipe)
    |> Ash.read_one!(authorize?: false)
  end

  @row "tbody tr"

  test "a batch made, changed and deleted on the server shows without a reload",
       %{conn: conn, admin: admin} do
    b = batch("B-2026-040")

    conn =
      conn
      |> visit("/batches")
      |> assert_has("a", text: "B-2026-040", exact: true)

    # Made: first in the table (the newest first).
    new = Factory.batch(admin, %{batch_number: "B-2026-999", recipe: b.recipe})

    conn =
      conn
      |> assert_has("#{@row}:first-child a", text: "B-2026-999", exact: true)
      |> assert_has("#{@row}[data-id='#{new.id}']", text: "planned")

    # Changed: its row in place.
    new = Ash.update!(new, %{volume: 77}, actor: admin)

    conn = assert_has(conn, "#{@row}[data-id='#{new.id}']", text: "77")

    # Deleted: out of the table.
    Ash.destroy!(new, actor: admin)

    conn
    |> refute_has("a", text: "B-2026-999", exact: true)
    |> assert_has("#{@row}:first-child a", text: "B-2026-040", exact: true)
  end

  test "another user on a batch shows on its row and on the batch", %{conn: conn} do
    b = batch("B-2026-040")
    ana = Factory.user(:brewer, %{name: "Ana Lima"})

    # Ana has the batch open: her channel says she is on it.
    {:ok, _reply, socket} =
      BreweryWeb.PyroManiacSocket
      |> socket("user:#{ana.id}", %{actor: ana})
      |> subscribe_and_join(PyroManiac.Solid.Channel, "pyro_maniac:page:BreweryWeb.BatchPage", %{
        "resources" => [@batch],
        "presence" => true
      })

    push(socket, "view:start", %{"resource" => @batch, "ids" => [b.id]})

    conn
    |> visit("/batches")
    |> assert_has("#{@row}[data-id='#{b.id}'] [role=img][aria-label='Viewing: Ana Lima']")
    # The admin's own batch page shows Ana, not the admin.
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: "B-2026-040")
    |> assert_has("[role=img][aria-label='Viewing: Ana Lima']")
    |> then(fn conn ->
      push(socket, "view:stop", %{"resource" => @batch})
      conn
    end)
    |> refute_has("[role=img][aria-label='Viewing: Ana Lima']")
  end

  test "the admin on a batch shows in the list of another session of the same page",
       %{conn: conn, admin: admin} do
    b = batch("B-2026-039")

    # The test listens on the record topic of batches as a list does.
    {:ok, _reply, _socket} =
      BreweryWeb.PyroManiacSocket
      |> socket("user:list", %{actor: Factory.user(:viewer)})
      |> subscribe_and_join(
        PyroManiac.Solid.Channel,
        "pyro_maniac:page:BreweryWeb.BatchesPage",
        %{
          "resources" => [@batch],
          "presence" => true
        }
      )

    topic = "pyro_maniac:presence:record:Brewery.Production.Batch"

    conn
    |> visit("/batches/#{b.id}")
    |> assert_has("h1", text: "B-2026-039")

    assert_receive %Phoenix.Socket.Message{
                     event: "presence",
                     payload: %{"topic" => ^topic, "users" => [%{"ids" => [id]} = user]}
                   },
                   5000

    assert id == b.id
    assert user["id"] == admin.id
  end

  @menu "[data-part=sidebar] nav[aria-label='Navigation']"
  @palette "dialog[open]"

  test "the shell's menu opens the pages, and its palette finds them", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("#{@menu} a[aria-current=page]", text: "Batches")
    |> assert_has("#{@menu} a", text: "Today")
    |> assert_has("#{@menu} a", text: "Recipes")
    |> click_link("#{@menu} a", "Quality tests")
    |> assert_path("/quality-tests")
    |> assert_has("h1", text: "Quality tests")
    |> assert_has("#{@menu} a[aria-current=page]", text: "Quality tests")
    # The command palette (Ctrl+K) lists the pages.
    |> press("body", "Control+k")
    |> assert_has("#{@palette} [role=option]", text: "Recipes")
    |> type("#{@palette} [role=combobox]", "recip")
    |> refute_has("#{@palette} [role=option]", text: "Batches")
    # Enter runs the active option: wait until the filtered list has made it Recipes.
    |> assert_has("#{@palette} [role=option][data-active]", text: "Recipes")
    |> press("#{@palette} [role=combobox]", "Enter")
    |> assert_path("/recipes")
    |> assert_has("h1", text: "Recipes")
  end

  test "an external item of the menu opens in its own tab, not in the app's router", %{conn: conn} do
    conn =
      conn
      |> visit("/batches")
      |> assert_has("#{@menu} a[target=_blank][rel=noopener]", text: "PyroManiac docs")

    # The page's uncaught errors and console errors reach the Logger
    # (phoenix_test_playwright's JsLogger), so none may be logged.
    log =
      capture_log([level: :error], fn ->
        conn
        |> click_link("#{@menu} a", "PyroManiac docs")
        |> assert_path("/batches")
        |> assert_has("h1", text: "Batches")
      end)

    assert log == ""
  end

  # The count of the Batches item (`count Batch do filter expr(late?) end`)
  # follows the late batches: one made or deleted on the server changes it.
  test "the late count of the Batches item follows the server", %{conn: conn, admin: admin} do
    b = batch("B-2026-040")
    late = fn -> Batch |> Ash.Query.filter(late?) |> Ash.count!(authorize?: false) end
    badge = fn n -> "nav [data-part='count'][title='#{n} late']" end
    n = late.()

    # No late batch shows no badge.
    shows = fn
      conn, 0 -> refute_has(conn, "nav a:has-text('Batches') [data-part='count']")
      conn, n -> assert_has(conn, badge.(n), text: "#{n}")
    end

    conn =
      conn
      |> visit("/batches")
      |> assert_has("h1", text: "Batches")
      |> shows.(n)

    new =
      Factory.batch(admin, %{
        batch_number: "B-2026-998",
        recipe: b.recipe,
        package_date: Date.add(Date.utc_today(), -3)
      })

    assert late.() == n + 1
    conn = assert_has(conn, badge.(n + 1), text: "#{n + 1}")

    Ash.destroy!(new, actor: admin)
    shows.(conn, n)
  end

  # The Shipments item counts the approval queue with `show_zero? true`:
  # when the last shipment is approved, it shows "0", where the late count
  # of Batches shows none.
  test "the Shipments item counts the shipments to approve, down to 0", %{
    conn: conn,
    admin: admin
  } do
    waiting =
      Brewery.Production.Shipment
      |> Ash.Query.filter(status == :awaiting_approval)
      |> Ash.read!(authorize?: false)

    n = length(waiting)
    assert n > 0
    badge = fn n -> "nav [data-part='count'][title='#{n} to approve']" end

    conn =
      conn
      |> visit("/shipments")
      |> assert_has(badge.(n), text: "#{n}")

    for s <- waiting, do: Ash.update!(s, %{}, action: :approve, actor: admin)

    assert_has(conn, badge.(0), text: "0")
  end
end
