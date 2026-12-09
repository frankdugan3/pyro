defmodule BreweryWeb.Browser.BatchBrowserTest do
  @moduledoc """
  A batch's forms and actions in headless Chromium, over the demo data:
  Add test, a create whose batch is fixed (`create(QualityTest, batch_id:
  batch.id)`); the measures, inputs of the update only
  (`pm_action_of(form) == :update`), saved by Mod+S; and Delete, confirmed.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, QualityTest}

  require Ash.Query

  @moduletag :playwright

  @modal ".pyro-dialog dialog[open]"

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

  defp first(stage) do
    Batch
    |> Ash.Query.filter(stage == ^stage)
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

  test "Add test: a test of this batch, whose batch is not an input", %{conn: conn} do
    batch = first(:fermenting)

    conn
    |> visit("/batches/#{batch.id}")
    |> click_button("Add test")
    |> within(@modal, fn dialog ->
      dialog
      |> assert_has("h2", text: "New quality test")
      |> refute_has("label", text: "Batch", exact: true)
      |> select("Kind", option: "Gravity", exact: false)
      |> fill_in("Value", with: "1.014", exact: false)
      |> fill_in("Unit", with: "SG", exact: false)
      |> click_button("Save")
    end)
    |> refute_has(@modal)
    |> assert_has("[role=tabpanel] tbody tr", text: "1.014")

    eventually(fn ->
      QualityTest
      |> Ash.Query.filter(batch_id == ^batch.id and kind == :gravity and value == 1.014)
      |> Ash.exists?(authorize?: false)
    end)
  end

  test "Add test: the kinds by their labels", %{conn: conn} do
    conn
    |> visit("/batches/#{first(:fermenting).id}")
    |> click_button("Add test")
    |> within(@modal, fn dialog ->
      # A Select's options are not visible: choosing one finds it by its label.
      dialog
      |> select("Kind", option: "pH", exact: false)
      |> select("Kind", option: "Microbiology", exact: false)
    end)
  end

  describe "the measures" do
    test "are in the batch's form, not in New batch", %{conn: conn} do
      conn
      |> visit("/batches/#{first(:fermenting).id}")
      |> assert_has("h2", text: "Measures")
      # In view mode the Card shows the values, and Edit makes them inputs.
      |> assert_has("dt", text: "OG")
      |> click_button("Edit")
      |> assert_has("label", text: "OG")
      |> visit("/batches")
      |> click_button("New batch")
      |> within(@modal, fn dialog ->
        dialog
        |> assert_has("h2", text: "New batch")
        |> assert_has("label", text: "Batch number")
        |> refute_has("h2", text: "Measures")
        |> refute_has("label", text: "OG", exact: true)
      end)
    end

    test "a planned batch has none yet", %{conn: conn} do
      planned = first(:planned)

      conn
      |> visit("/batches/#{planned.id}")
      |> assert_has("h1", text: planned.batch_number)
      |> click_button("Edit")
      |> assert_has("label", text: "Brew log")
      |> refute_has("h2", text: "Measures")
    end

    test "Save saves the measured final gravity", %{conn: conn} do
      batch = first(:fermenting)

      conn
      |> visit("/batches/#{batch.id}")
      |> click_button("Edit")
      |> fill_in("FG", with: "1.011", exact: true)
      |> click_button("form button[type=submit]", "Save")
      # Saved, the Card is in view mode again, with the new value.
      |> assert_has("button", text: "Edit")
      |> assert_has("dd", text: "1.011")

      eventually(fn -> Decimal.equal?(reload(batch).actual_fg || 0, Decimal.new("1.011")) end)
    end

    test "Mod+S saves the measured final gravity", %{conn: conn} do
      batch = first(:fermenting)

      conn =
        conn
        |> visit("/batches/#{batch.id}")
        |> click_button("Edit")
        |> fill_in("FG", with: "1.011", exact: true)

      # The key goes to the input that the user typed in.
      {:ok, id} =
        PlaywrightEx.Frame.evaluate(conn.frame_id,
          expression:
            "() => [...document.querySelectorAll('label')].find(l => l.textContent.trim() === 'FG').htmlFor",
          is_function: true,
          timeout: 5000
        )

      press(conn, "[id='#{id}']", "Control+s")

      eventually(fn -> Decimal.equal?(reload(batch).actual_fg || 0, Decimal.new("1.011")) end)
    end
  end

  test "Mod+S saves New batch from its dialog", %{conn: conn} do
    conn
    |> visit("/batches")
    |> click_button("New batch")
    |> within(@modal, fn dialog ->
      dialog
      |> assert_has("h2", text: "New batch")
      |> fill_in("Batch number", with: "B-2026-980", exact: false)
      |> select("Recipe", option: "Hazy Daze", exact: false)
    end)
    |> press("#{@modal} button[data-shortcut='PyroManiac:save']", "Control+s")
    |> refute_has(@modal)
    |> assert_has("a", text: "B-2026-980", exact: true)

    eventually(fn ->
      Batch |> Ash.Query.filter(batch_number == "B-2026-980") |> Ash.exists?(authorize?: false)
    end)
  end

  test "Delete, confirmed, deletes the batch and its row", %{conn: conn, admin: admin} do
    batch = Factory.batch(admin, %{batch_number: "B-2026-990"})
    menu = "tr[data-id='#{batch.id}'] button[aria-label='Actions for B-2026-990']"

    conn
    |> visit("/batches?f[q][by_number]=B-2026-990")
    |> click(menu)
    |> click("[role=menu]:popover-open [role=menuitem]", "Delete")
    |> assert_has("[role=alertdialog]", text: "Delete the batch? Its quality tests go with it.")
    |> click_button("Confirm")
    |> refute_has("tr[data-id='#{batch.id}']")

    eventually(fn ->
      Batch |> Ash.Query.filter(id == ^batch.id) |> Ash.read!(authorize?: false) == []
    end)
  end
end
