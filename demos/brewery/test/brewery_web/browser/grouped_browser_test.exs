defmodule BreweryWeb.Browser.GroupedBrowserTest do
  @moduledoc """
  Grouped numbers, export and import in headless Chromium, over the demo
  data: Today's metrics, chart and pivot table; the Batches table's total
  volume and its rows grouped by stage; the export of the batches to CSV
  and Excel (picked rows at once, everything as a job and a notification);
  the import of ingredients' stock from a CSV file and an Excel workbook.

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{Batch, ExportFile, Ingredient, Staff}
  alias PlaywrightEx.{Download, EventWaiter, Page}

  require Ash.Query

  @moduletag :playwright

  setup %{conn: conn} do
    capture_io(fn -> Code.eval_file("priv/repo/seeds.exs") end)
    admin = user("admin@brewery.test")
    %{conn: sign_in(conn, admin)}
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

  # A whole number as the page shows it in English: `12,345`.
  defp en(nil), do: "0"

  defp en(%Decimal{} = d), do: d |> Decimal.round(0) |> Decimal.to_integer() |> en()

  defp en(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.graphemes()
    |> Enum.chunk_every(3)
    |> Enum.join(",")
    |> String.reverse()
  end

  # A sum of the volumes (a unit of ash_localize): its number of liters.
  defp volume(query),
    do: query |> Ash.sum!(:volume, authorize?: false) |> PyroManiac.Localize.plain()

  test "Today: the late batches, the volume of the month, the volume by stage, brewer by stage",
       %{conn: conn} do
    # A batch of this month and one of the last: the volume's trend shows.
    admin = Factory.user(:admin)
    last_month = Date.utc_today() |> Date.beginning_of_month() |> Date.shift(month: -1)
    Factory.batch(admin, %{brew_date: Date.utc_today(), volume: 100})
    Factory.batch(admin, %{brew_date: last_month, volume: 80})

    late = Batch |> Ash.Query.for_read(:late) |> Ash.count!(authorize?: false)

    ready =
      Brewery.Production.Tank
      |> Ash.Query.filter(status == :available)
      |> Ash.count!(authorize?: false)

    month = Batch |> Ash.Query.for_read(:this_month) |> volume()

    brewer =
      Staff |> Ash.Query.sort(:name) |> Ash.Query.limit(1) |> Ash.read_one!(authorize?: false)

    conn =
      conn
      |> visit("/today")
      |> assert_has("a[data-part='body'] [data-part='label']", text: "Late batches")
      |> assert_has("a[data-part='body'] [data-part='number']", text: en(late), exact: true)
      |> assert_has("[data-part='label']", text: "Volume brewed this month")

    conn
    |> assert_has("[data-part='number']", text: en(month), exact: true)
    |> assert_has("[data-part='trend'] [data-part='period']", text: "vs. last month")
    # `:pm-call` of Tank.count_ready, with the actor.
    |> assert_has("[data-part='label']", text: "Tanks ready")
    |> assert_has("[data-part='number']", text: en(ready), exact: true)
    |> assert_has("caption", text: "Volume by stage")
    # Each bar links to the batches of its stage.
    |> assert_has(".pyro-bar-chart tr[data-part='row'][data-id='fermenting'] [data-part='link']",
      text: "Fermenting"
    )
    |> assert_has("caption", text: "Batches by brewer and stage")
    |> assert_has("th", text: brewer.name)
    # The sections of the page stay.
    |> assert_has("h2", text: "Late")
    |> assert_has("h2", text: "In production")
  end

  test "Batches: the total volume in the footer, and the rows grouped by stage", %{conn: conn} do
    total = volume(Batch)
    brewing = Batch |> Ash.Query.filter(stage == :brewing)
    brewing_count = Ash.count!(brewing, authorize?: false)

    conn
    |> visit("/batches")
    |> assert_has("tfoot [data-part='summary']", text: en(total) <> " L", exact: true)
    |> click("[role='tab']", "By stage")
    |> assert_has("tr[data-part='group-row'][data-id='brewing'] [data-part='group-label']",
      text: "Brewing (#{brewing_count})"
    )
    |> assert_has(
      "tr[data-part='group-row'][data-id='brewing'] [data-column='volume'] [data-part='group-summary']",
      text: en(volume(brewing)) <> " L",
      exact: true
    )
    |> click("tr[data-part='group-row'][data-id='brewing'] [data-part='group-toggle']")
    |> assert_has(
      "tr[data-part='group-row'][data-id='brewing'] [data-part='group-toggle'][aria-expanded='false']"
    )
  end

  # Clicks the button named `label` (an icon button: its `aria-label`), or
  # runs `click`, and gives the file that the browser downloads.
  defp download(conn, label) when is_binary(label),
    do: download(conn, &click(&1, "button[aria-label='#{label}']"))

  defp download(conn, click) do
    unwrap(conn, fn %{page_id: page_id} ->
      {:ok, pending} = Page.expect_download(page_id, timeout: 10_000)
      send(self(), {:pending, pending})
    end)

    assert_received {:pending, pending}

    try do
      click.(conn)
      {:ok, download} = Page.await_download(pending)
      path = Path.join(System.tmp_dir!(), "brewery-#{System.unique_integer([:positive])}")
      :ok = Download.save_as(download, path, timeout: 10_000)
      {download.suggested_filename, File.read!(path)}
    after
      EventWaiter.cancel(pending)
    end
  end

  test "Export: the rows picked in the table download at once, as CSV and as Excel",
       %{conn: conn} do
    [newest, other] =
      Batch
      |> Ash.Query.sort(batch_number: :desc)
      |> Ash.Query.limit(2)
      |> Ash.read!(authorize?: false)

    conn =
      conn
      |> visit("/batches")
      |> assert_has("a", text: newest.batch_number)
      |> check("Select #{newest.batch_number}")

    {name, csv} = download(conn, "Export CSV")
    assert name == "batches.csv"
    assert csv =~ "Batch,Recipe,Stage,Brew day,Volume"
    assert csv =~ newest.batch_number
    refute csv =~ other.batch_number

    {name, xlsx} = download(conn, "Export Excel")
    assert name == "batches.xlsx"
    assert {:ok, files} = :zip.unzip(xlsx, [:memory])
    sheet = Enum.find_value(files, fn {n, data} -> n == ~c"xl/worksheets/sheet1.xml" && data end)
    assert sheet =~ newest.batch_number
    refute sheet =~ other.batch_number
  end

  test "Export: a full export is a job; its notification downloads the file", %{conn: conn} do
    newest =
      Batch
      |> Ash.Query.sort(batch_number: :desc)
      |> Ash.Query.limit(1)
      |> Ash.read_one!(authorize?: false)

    conn =
      conn
      |> visit("/batches")
      |> assert_has("a", text: newest.batch_number)
      |> click("button[aria-label='Export CSV']")
      |> assert_has(".pyro-toast", text: "The export is being prepared")

    assert_eventually(fn -> Ash.read!(ExportFile, authorize?: false) != [] end)
    assert %{success: 1} = Oban.drain_queue(queue: :exports)

    conn =
      conn
      |> assert_has(".pyro-notifications [data-part~=count]")
      |> click(".pyro-notifications [data-part~=trigger]")
      |> assert_has(".pyro-notifications [data-part~=open]",
        text: "Your export batches.csv is ready."
      )

    {name, csv} =
      download(conn, fn session ->
        click(
          session,
          ".pyro-notifications [data-part~=open]",
          "Your export batches.csv is ready."
        )
      end)

    assert name == "batches.csv"
    assert csv =~ newest.batch_number
  end

  defp wait_and_retry(fun, tries) do
    Process.sleep(100)
    assert_eventually(fun, tries - 1)
  end

  defp assert_eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the condition never held")
      true -> wait_and_retry(fun, tries)
    end
  end

  test "Import: the stock of ingredients from a CSV file, with a preview of its errors",
       %{conn: conn} do
    path = Path.join(System.tmp_dir!(), "stock-#{System.unique_integer([:positive])}.csv")
    File.write!(path, "name,kind,stock_kg\nImport Malt,malt,25\nImport Hop,hop,3.5\n,malt,4\n")

    conn
    |> visit("/ingredients")
    |> click_button("Import CSV")
    |> within("dialog[open]", fn session ->
      session
      |> upload("CSV or Excel file", path)
      |> assert_has("[data-part='import-summary']", text: "2 of 3 rows can be imported")
      |> assert_has("[data-part='import-errors'] li", text: "Row 3:")
      |> click_button("Import 2 rows")
    end)
    |> assert_has(".pyro-toast", text: "2 records imported")
    |> refute_has("dialog[open]")

    malt =
      Ingredient
      |> Ash.Query.filter(name == "Import Malt")
      |> Ash.read_one!(authorize?: false)

    assert Decimal.equal?(malt.stock_kg, 25)
  end

  test "Import: the stock of ingredients from an Excel workbook, read on the server",
       %{conn: conn} do
    path = Path.join(System.tmp_dir!(), "stock-#{System.unique_integer([:positive])}.xlsx")

    File.write!(
      path,
      PyroManiac.Export.xlsx([
        ["Name", "Kind", "Stock kg"],
        ["Excel Malt", "malt", 12],
        ["Excel Hop", "hop", Decimal.new("0.5")]
      ])
    )

    conn
    |> visit("/ingredients")
    |> click_button("Import CSV")
    |> within("dialog[open]", fn session ->
      session
      |> upload("CSV or Excel file", path)
      |> assert_has("[data-part='import-summary']", text: "2 of 2 rows can be imported")
      |> click_button("Import 2 rows")
    end)
    |> assert_has(".pyro-toast", text: "2 records imported")

    hop =
      Ingredient
      |> Ash.Query.filter(name == "Excel Hop")
      |> Ash.read_one!(authorize?: false)

    assert Decimal.equal?(hop.stock_kg, Decimal.new("0.5"))
  end
end
