defmodule BreweryWeb.Browser.WorkflowBrowserTest do
  @moduledoc """
  Workflows, swimlanes and trees in headless Chromium, over the demo data:
  a recipe's state machine (`:pm-workflow` on Steps; `:pm-run` shows only the
  transitions of the state), a shipment's approval (AshWorkflow), the
  cellar's board in a row for each assignee (`:pm-swimlanes`: a task moved into
  another assignee's row is theirs; Add row adds the row of a person
  without tasks), and the tree of the ingredient
  categories (`:pm-reorder` on a TreeView: a category moved into another one
  stays there after a reload).

      mise run browsers
      npm --prefix assets run build:test
      BREWERY_BROWSER_TESTS=1 mix test --only playwright
  """
  use PhoenixTest.Playwright.Case, async: false

  import ExUnit.CaptureIO

  alias Brewery.Factory
  alias Brewery.Production.{CellarStage, CellarTask, IngredientCategory, Recipe, Shipment, Staff}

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

  defp one(query), do: query |> Ash.Query.limit(1) |> Ash.read_one!(authorize?: false)
  defp reload(record), do: Ash.get!(record.__struct__, record.id, authorize?: false)

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the record did not change")
      true -> Process.sleep(100) && eventually(fun, tries - 1)
    end
  end

  test "a recipe's state: the steps, and only the transitions it allows", %{conn: conn} do
    recipe = Recipe |> Ash.Query.filter(status == :draft) |> Ash.Query.sort(:name) |> one()

    conn =
      conn
      |> visit("/recipes/#{recipe.id}")
      |> assert_has("h1", text: recipe.name)
      |> assert_has("li[aria-current='step']", text: "Draft")
      |> assert_has("button", text: "Activate")
      |> refute_has("button", text: "Retire")
      |> refute_has("button", text: "Revise")
      |> click_button("Activate")
      |> assert_has("li[aria-current='step']", text: "Active")
      |> assert_has("button", text: "Retire")
      |> assert_has("button", text: "Revise")
      |> refute_has("button", text: "Activate")

    eventually(fn -> reload(recipe).status == :active end)

    conn
    |> reload_page()
    |> assert_has("li[aria-current='step']", text: "Active")
  end

  test "a shipment's approval: submit, then approve, step by step", %{conn: conn} do
    shipment = Shipment |> Ash.Query.filter(status == :draft) |> Ash.Query.sort(:number) |> one()

    conn
    |> visit("/shipments/#{shipment.id}")
    |> assert_has("h1", text: shipment.number)
    |> assert_has("li[aria-current='step']", text: "Draft")
    |> refute_has("button", text: "Approve")
    |> click_button("Submit")
    |> click_button("Confirm")
    |> assert_has("li[aria-current='step']", text: "Awaiting approval")
    |> assert_has("button", text: "Reject")
    |> click_button("Approve")
    |> click_button("Confirm")
    |> assert_has("li[aria-current='step']", text: "Approved")
    |> assert_has("button", text: "Ship")
    |> refute_has("button", text: "Approve")

    eventually(fn -> reload(shipment).status == :approved end)
  end

  test "the cellar by assignee: a task moved into another row changes its assignee",
       %{conn: conn, admin: admin} do
    [ana, ben] =
      for name <- ["Ana Brewer", "Ben Kowalski"],
          do: Staff |> Ash.Query.filter(name == ^name) |> one()

    todo = CellarStage |> Ash.Query.filter(name == "To do") |> one()

    task =
      Ash.create!(
        CellarTask,
        %{title: "Swim lane test", stage_id: todo.id, assignee_id: ana.id},
        actor: admin
      )

    # The rows are the assignees of the tasks, by name: Ben's row is there.
    Ash.create!(CellarTask, %{title: "Ben's task", stage_id: todo.id, assignee_id: ben.id},
      actor: admin
    )

    cell = fn staff ->
      "section[data-part~='row'][data-id='#{staff.id}'] section[data-id='#{todo.id}']"
    end

    handle = "button[aria-label='Move Swim lane test']"

    conn
    |> visit("/cellar?view=assignees")
    |> assert_has("#{cell.(ana)} li[data-id='#{task.id}']")
    # The task is the last of Ana's To do: Down goes on into Ben's To do.
    |> press(handle, " ")
    |> press(handle, "ArrowDown")
    |> press(handle, " ")
    |> assert_has("#{cell.(ben)} li[data-id='#{task.id}']")

    eventually(fn ->
      t = reload(task)
      t.assignee_id == ben.id and t.stage_id == todo.id
    end)
  end

  test "the cellar by assignee: Add row finds a person without tasks and adds their row",
       %{conn: conn, admin: admin} do
    zoe = Ash.create!(Staff, %{name: "Zoë Rowland", role: :cellar}, actor: admin)
    row = "section[data-part~='row'][data-id='#{zoe.id}']"

    conn
    |> visit("/cellar?view=assignees")
    |> assert_has("section[data-part~='row']")
    |> refute_has(row)
    |> click("[data-part~='add-row'] input")
    |> type("[data-part~='add-row'] input", "Zoë")
    |> assert_has("[data-part~='add-row'] [role='option']", text: "Zoë Rowland")
    |> click("[data-part~='add-row'] [role='option']", "Zoë Rowland")
    |> assert_has("#{row} h2", text: "Zoë Rowland")
  end

  test "a category moved into another one stays there after a reload", %{conn: conn} do
    [yeasts, adjuncts] =
      for name <- ["Yeasts", "Adjuncts"],
          do: IngredientCategory |> Ash.Query.filter(name == ^name) |> one()

    handle = "button[aria-label='Move Adjuncts']"
    inside = "[data-id='#{yeasts.id}'] [data-id='#{adjuncts.id}']"

    conn =
      conn
      |> visit("/ingredient-categories")
      |> assert_has("[role=treegrid] [data-id='#{adjuncts.id}']")
      |> refute_has(inside)
      # Adjuncts is the last category: Right takes it one level deeper, into
      # Yeasts (after Lager).
      |> press(handle, " ")
      |> press(handle, "ArrowRight")
      |> press(handle, " ")
      |> assert_has(inside)

    eventually(fn -> reload(adjuncts).parent_id == yeasts.id end)

    conn
    |> reload_page()
    |> assert_has(inside)
  end
end
