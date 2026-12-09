defmodule BreweryWeb.Browser.ConflictBrowserTest do
  @moduledoc """
  Edit conflicts outside a form, in headless Chromium: an inline edit of a
  batch that another session changed since the table read it. The edit
  shows at once (optimistic), the server refuses its version, the cell
  shows theirs, and a toast lists theirs and mine with Apply mine again.

      mise run test:browser-assets
      mise run test:browser -- test/brewery_web/browser/conflict_browser_test.exs
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.Batch

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    admin = user("admin@brewery.test")
    %{conn: sign_in(conn, admin), admin: admin}
  end

  defp user(email) do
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

  defp planned do
    Batch
    |> Ash.Query.filter(stage == :planned)
    |> Ash.Query.sort(batch_number: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read_one!(authorize?: false)
  end

  defp reload(batch), do: Ash.get!(Batch, batch.id, authorize?: false)

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  # A date input takes its value whole (typing goes by its segments).
  defp fill_cell(conn, selector, %Date{} = day) do
    {:ok, _} =
      PlaywrightEx.Frame.fill(conn.frame_id,
        selector: selector,
        value: Date.to_iso8601(day),
        timeout: 5000
      )

    conn
  end

  defp shown(day), do: Calendar.strftime(day, "%b %-d, %Y")

  test "an inline edit after another session changed the batch: theirs, then mine again",
       %{conn: conn, admin: admin} do
    b = planned()
    start = b.brew_date || Date.utc_today()
    theirs = Date.add(start, 10)
    mine = Date.add(start, 3)
    cell = "tr[data-id='#{b.id}'] [data-part~='cell'][data-column='brew_date']"
    input = "#{cell} [data-part~='cell-editor'] input"

    conn =
      conn
      |> visit("/batches?f[q][by_number]=#{b.batch_number}")
      |> assert_has(cell)

    # Another session reschedules the batch; its realtime message is held
    # back, so the table still shows the version it read.
    {_batch, _notifications} =
      b
      |> reload()
      |> Ash.Changeset.for_update(:schedule, %{brew_date: theirs}, actor: admin)
      |> Ash.update!(return_notifications?: true)

    conn
    |> evaluate(
      "document.querySelector(#{Jason.encode!(cell)}).dispatchEvent(new MouseEvent('dblclick', { bubbles: true }))"
    )
    |> assert_has(input)
    |> fill_cell(input, mine)
    |> press(input, "Enter")
    |> assert_has(".pyro-toast", text: "Someone else changed this record in the meantime")
    |> assert_has(".pyro-toast",
      text: "Brew date: #{Date.to_iso8601(theirs)} now, #{Date.to_iso8601(mine)} in your changes"
    )
    # The cell shows theirs, and the record keeps it until the user chooses.
    |> assert_has(cell, text: shown(theirs))
    |> then(fn conn ->
      assert reload(b).brew_date == theirs
      conn
    end)
    |> click_button("Apply mine again")
    |> assert_has(cell, text: shown(mine))

    eventually(fn -> reload(b).brew_date == mine end)
  end
end
