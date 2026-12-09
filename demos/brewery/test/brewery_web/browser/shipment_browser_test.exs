defmodule BreweryWeb.Browser.ShipmentBrowserTest do
  @moduledoc """
  A shipment in headless Chromium, over the demo data: its lines, each
  saved by its own form, one added (a create whose shipment is fixed) and
  one removed; its notes, the comments of the team on a timeline
  (`:pm-comments` on a Timeline), written in the drawer of its comments; and
  a comment edited and deleted by its author.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Comment, Shipment, ShipmentLine}

  require Ash.Query

  @moduletag :playwright

  @modal ".pyro-dialog dialog[open]"
  @drawer ".pyro-drawer dialog[open]"

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    admin = seeded("admin@brewery.test")
    %{conn: sign_in(conn, admin), admin: admin}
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

  defp shipment(number) do
    Shipment
    |> Ash.Query.filter(number == ^number)
    |> Ash.Query.load(lines: :batch)
    |> Ash.read_one!(authorize?: false)
  end

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  defp line(id), do: "form[data-line='#{id}']"

  test "a line saved by its form, one added and one removed", %{conn: conn} do
    s = shipment("S-2026-014")
    [first | _] = s.lines

    conn =
      conn
      |> visit("/shipments/#{s.id}")
      |> assert_has("[role=tab][aria-selected=true]", text: "Lines")
      |> within(line(first.id), fn form ->
        form
        |> fill_in("Kegs", with: "12", exact: false)
        |> click_button("Save")
      end)

    eventually(fn -> Ash.get!(ShipmentLine, first.id, authorize?: false).kegs == 12 end)

    conn =
      conn
      |> click_button("Add a line")
      |> within(@modal, fn dialog ->
        dialog
        |> assert_has("h2", text: "New shipment line")
        |> fill_in("Description", with: "Taproom glasses", exact: false)
        |> fill_in("Cases", with: "2", exact: false)
        |> click_button("Save")
      end)
      |> refute_has(@modal)
      |> assert_has("form[data-line]", count: length(s.lines) + 1)

    eventually(fn -> length(shipment("S-2026-014").lines) == length(s.lines) + 1 end)

    conn
    |> within(line(first.id), &click_button(&1, "Remove the line"))
    |> assert_has("[role=alertdialog]", text: "Remove the line?")
    |> click_button("Confirm")
    |> refute_has(line(first.id))

    eventually(fn ->
      ShipmentLine |> Ash.Query.filter(id == ^first.id) |> Ash.read!(authorize?: false) == []
    end)
  end

  test "the notes of a shipment are its comments, on a timeline", %{conn: conn} do
    s = shipment("S-2026-006")

    conn
    |> visit("/shipments/#{s.id}?tab=notes")
    |> assert_has("[role=tab][aria-selected=true]", text: "Notes")
    |> assert_has(".pyro-timeline li", text: "Sam Lindqvist")
    |> assert_has(".pyro-timeline li", text: "the dock is at the back")
    |> assert_has(".pyro-timeline li", text: "Load the kegs last")
  end

  test "a comment written in the drawer shows on the notes", %{conn: conn} do
    s = shipment("S-2026-014")

    conn
    |> visit("/shipments/#{s.id}?tab=notes")
    |> assert_has("[role=tab][aria-selected=true]", text: "Notes")
    |> click_button("Comments")
    |> assert_has("#{@drawer} h1", text: "Comments on S-2026-014")
    |> type("#{@drawer} textarea", "Dock 3, at nine.")
    |> click_button("#{@drawer} button", "Post")
    |> assert_has("#{@drawer} [data-part~=body-html]", text: "Dock 3, at nine.")
    |> press("#{@drawer} h1", "Escape")
    |> refute_has(@drawer)
    |> assert_has(".pyro-timeline li", text: "Dock 3, at nine.")
  end

  test "its author edits a comment, then deletes it", %{conn: conn} do
    sam = seeded("sales@brewery.test")
    s = shipment("S-2026-006")

    comment =
      Comment
      |> Ash.Query.filter(shipment_id == ^s.id and contains(body, "dock is at the back"))
      |> Ash.read_one!(authorize?: false)

    c = "[data-comment='#{comment.id}']"

    conn
    |> sign_in(sam)
    |> visit("/shipments/#{s.id}/comments")
    |> assert_has("h1", text: "Comments on S-2026-006")
    # Only the author's own comments have Edit and Delete.
    |> refute_has("[data-comment]:not(#{c}) [data-part~=edit]")
    |> click_button("#{c} [data-part~=edit]", "Edit")
    |> assert_has("[data-part~=editing]:visible", text: "Editing your comment")
    |> fill_in("Comment", with: "The dock is at the back; deliver before 10:00.", exact: true)
    |> click_button("Save")
    |> assert_has("#{c} [data-part~=body-html]", text: "deliver before 10:00")
    |> assert_has("#{c} [data-part~=edited]", text: "edited")
    |> click_button("#{c} [data-part~=delete]", "Delete")
    |> assert_has("#{c} [data-part~=deleted]", text: "This comment was deleted.")

    eventually(fn -> Ash.get!(Comment, comment.id, authorize?: false).deleted_at != nil end)
  end
end
