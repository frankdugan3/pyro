defmodule BreweryWeb.Browser.FiltersBrowserTest do
  @moduledoc """
  The conditions of the batches' FilterBar in headless Chromium, over the
  demo data (priv/repo/seeds.exs): Filter opens the condition editor in a
  popover, Apply adds a condition (a chip, and `?f[stage]=…` in the URL),
  the chip opens the editor on its condition, and the chip's Remove drops
  it. With `:pm-search-counts`, a field's values show their counts under the rest of
  the filter ("Fermenting (3)").

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.Batch
  alias PhoenixTest.Playwright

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

  # The batch with the highest number whose stage `fun` accepts: the first
  # one of its stage on the list (the highest numbers first).
  defp first_batch(admin, fun) do
    Batch
    |> Ash.Query.sort(batch_number: :desc)
    |> Ash.read!(actor: admin)
    |> Enum.find(&fun.(&1.stage))
  end

  # The label of Fermenting in the editor: its facet count, without a filter.
  defp fermenting_label(admin) do
    count =
      Batch
      |> Ash.Query.filter(stage == :fermenting)
      |> Ash.count!(actor: admin)

    "Fermenting (#{count})"
  end

  test "the editor counts the values of a field under the rest of the filter",
       %{conn: conn, admin: admin} do
    conn
    # A condition on the stage itself does not count: with the list on
    # Planned, Fermenting keeps its count.
    |> visit("/batches?f[stage]=planned")
    |> assert_has("h1", text: "Batches")
    |> Playwright.click_button(nil, "Filter", exact: true)
    |> click(~s([role="option"][data-value="stage"]))
    # The select waits for the option of that label: the count has come.
    |> select("Value of Stage", option: fermenting_label(admin))
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_path("/batches", query_params: %{"f" => %{"stage" => "fermenting"}})
  end

  test "the batches: add a condition, edit it from its chip, and remove it",
       %{conn: conn, admin: admin} do
    fermenting = first_batch(admin, &(&1 == :fermenting))
    other = first_batch(admin, &(&1 != :fermenting))

    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> assert_has("a", text: other.batch_number, exact: true)
    # Add: Filter, the field, its value, Apply.
    |> Playwright.click_button(nil, "Filter", exact: true)
    |> click(~s([role="option"][data-value="stage"]))
    # `:pm-search-counts`: each stage with its count, under the rest of the filter.
    |> select("Value of Stage", option: fermenting_label(admin))
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_path("/batches", query_params: %{"f" => %{"stage" => "fermenting"}})
    |> assert_has("button", text: "Stage is Fermenting", exact: true)
    |> assert_has("a", text: fermenting.batch_number, exact: true)
    |> refute_has("a", text: other.batch_number, exact: true)
    # Edit: the chip opens the editor on its condition; a new operator
    # keeps the value.
    |> Playwright.click_button(nil, "Stage is Fermenting", exact: true)
    |> select("Operator", option: "is not")
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_path("/batches", query_params: %{"f" => %{"stage" => %{"not_eq" => "fermenting"}}})
    |> assert_has("button", text: "Stage is not Fermenting", exact: true)
    |> refute_has("button", text: "Stage is Fermenting", exact: true)
    |> assert_has("a", text: other.batch_number, exact: true)
    |> refute_has("a", text: fermenting.batch_number, exact: true)
    # Remove: the chip's Remove drops the condition.
    |> click_button("Remove filter Stage is not Fermenting")
    |> assert_path("/batches", query_params: %{})
    |> refute_has("button", text: "Stage is not Fermenting", exact: true)
    |> assert_has("a", text: other.batch_number, exact: true)
  end

  test "the editor's focus: the search of the fields for a new condition, the operator for a chip",
       %{conn: conn, admin: admin} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> Playwright.click_button(nil, "Filter", exact: true)
    |> assert_has(~s(input[data-part~="search"][role="combobox"]:focus))
    |> click(~s([role="option"][data-value="stage"]))
    |> assert_has(~s(select[data-part~="operator"]:focus))
    |> select("Value of Stage", option: fermenting_label(admin))
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_has("button", text: "Stage is Fermenting", exact: true)
    |> Playwright.click_button(nil, "Stage is Fermenting", exact: true)
    |> assert_has(~s(select[data-part~="operator"]:focus))
  end

  test "a missing value is the description of the value's input", %{conn: conn} do
    conn
    |> visit("/batches")
    |> assert_has("h1", text: "Batches")
    |> Playwright.click_button(nil, "Filter", exact: true)
    |> click(~s([role="option"][data-value="volume"]))
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_has(~s([data-part~="missing-value"][id$="-missing-value"]), text: "Enter a value.")
    # The value's control (labelled "Value of Volume" by its hidden label)
    # names the problem in its description.
    |> assert_has(
      ~s([data-part~="value"] input[type="number"][aria-describedby$="-missing-value"])
    )
  end

  test "a range on Volume: two conditions of one field, each its own chip",
       %{conn: conn, admin: admin} do
    inside = Factory.batch(admin, %{batch_number: "B-2099-001", volume: 1200})
    above = Factory.batch(admin, %{batch_number: "B-2099-002", volume: 2000})

    conn
    |> visit("/batches")
    |> assert_has("a", text: above.batch_number, exact: true)
    |> Playwright.click_button(nil, "Filter", exact: true)
    |> click(~s([role="option"][data-value="volume"]))
    |> select("Operator", option: "is greater than")
    |> fill_in("Value of Volume", with: "1100")
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_has("button", text: "Volume is greater than 1100", exact: true)
    |> Playwright.click_button(nil, "Filter", exact: true)
    |> click(~s([role="option"][data-value="volume"]))
    |> select("Operator", option: "is less than")
    |> fill_in("Value of Volume", with: "1500")
    |> Playwright.click_button(nil, "Apply", exact: true)
    |> assert_path("/batches",
      query_params: %{"f" => %{"volume" => %{"greater_than" => "1100", "less_than" => "1500"}}}
    )
    |> assert_has("button", text: "Volume is greater than 1100", exact: true)
    |> assert_has("button", text: "Volume is less than 1500", exact: true)
    |> assert_has("a", text: inside.batch_number, exact: true)
    |> refute_has("a", text: above.batch_number, exact: true)
    # Each chip removes its own condition.
    |> click_button("Remove filter Volume is less than 1500")
    |> assert_path("/batches", query_params: %{"f" => %{"volume" => %{"greater_than" => "1100"}}})
    |> assert_has("a", text: above.batch_number, exact: true)
  end
end
