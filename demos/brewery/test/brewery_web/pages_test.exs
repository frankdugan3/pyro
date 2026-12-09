defmodule BreweryWeb.PagesTest do
  @moduledoc """
  The pages of BreweryWeb.UI without a browser: their routes and titles,
  the reads that authorize them, the navigation that opens them, the
  routes file that `mix compile` writes, and the reads that they run.
  """
  use Brewery.DataCase, async: true

  alias Brewery.Factory
  alias Brewery.Production.{Batch, QualityTest, Recipe}
  alias BreweryWeb.{BatchesPage, BatchPage, Navigation, RecipePage, TodayPage}
  alias PyroManiac.Navigation.{Authorization, Info}

  require Ash.Query

  test "each page has its route, its title and the read that authorizes it" do
    assert BatchesPage.route() == "/batches"
    assert BatchPage.route() == "/batches/:id"
    assert RecipePage.route() == "/recipes/:id"
    assert TodayPage.route() == "/today"

    assert Pyro.Component.Info.title(BatchesPage) == "Batches"
    assert Pyro.Component.Info.route_params(BatchPage) == [:id]

    assert BatchesPage.authorize_with() == {Batch, :read}
    assert RecipePage.authorize_with() == {Recipe, :read}
    assert TodayPage.authorize_with() == {Batch, :read}
  end

  test "the navigation opens Today and Batches by the routes of the pages" do
    assert Info.path_for_page(Navigation, TodayPage) == "/today"
    assert Info.path_for_page(Navigation, BatchesPage) == "/batches"
  end

  # The shell's menu (`:pm-navigation` on BreweryWeb.Shell) reads it from the
  # companion: only the items whose page the actor may open.
  test "the shell's menu: the items that the actor may open, and the palette" do
    nav = fn actor ->
      {:ok, data} =
        PyroManiac.Solid.Companion.nav(
          :brewery,
          %{"navigation" => "BreweryWeb.Navigation"},
          %{actor: actor, tenant: nil, context: %{}}
        )

      data
    end

    data = nav.(Factory.user(:viewer))

    # The groups, by the work of the brewery; the team's group, whose page
    # is for the managers, is not the viewer's.
    tree =
      Enum.map(data["tree"], fn
        %{"kind" => "group"} = group ->
          {group["label"], Enum.map(group["items"], &{&1["label"], &1["href"]})}

        item ->
          {item["label"], item["href"]}
      end)

    assert tree == [
             {"Dashboard", "/"},
             {"Today", "/today"},
             {"Reports", "/reports"},
             {"Production",
              [
                {"Batches", "/batches"},
                {"Recipes", "/recipes"},
                {"Cellar", "/cellar"},
                {"Tanks", "/tanks"},
                {"Quality tests", "/quality-tests"}
              ]},
             {"Inventory",
              [
                {"Ingredients", "/ingredients"},
                {"Ingredient categories", "/ingredient-categories"},
                {"Suppliers", "/suppliers"}
              ]},
             {"Sales", [{"Shipments", "/shipments"}, {"Customers", "/customers"}]},
             {"PyroManiac docs", "https://github.com/frankdugan3/pyro_maniac"}
           ]

    batches = data["tree"] |> Enum.at(3) |> Map.get("items") |> hd()
    assert %{"icon" => "beer", "external" => false, "kind" => "item"} = batches

    # Batches counts the late batches (a count badge).
    assert %{
             "resource" => "Brewery.Production.Batch",
             "label" => "late",
             "decoration" => "warning",
             "showZero" => false
           } = batches["count"]

    # Shipments counts the approval queue, and shows a zero.
    shipments = Enum.find(data["tree"], &(&1["label"] == "Sales"))["items"] |> hd()

    assert %{"label" => "to approve", "showZero" => true} = shipments["count"]

    # A manager has the team.
    assert {"Team", [{"Staff", "/staff"}]} in Enum.map(
             nav.(Factory.user(:manager))["tree"],
             &{&1["label"], Enum.map(&1["items"] || [], fn i -> {i["label"], i["href"]} end)}
           )

    # Today counts the actor's unread notifications.
    assert %{"resource" => "Brewery.Production.Notification", "label" => "unread"} =
             Enum.at(data["tree"], 1)["count"]

    assert {:ok, %{"counts" => %{"batches" => n, "today" => unread}}} =
             PyroManiac.Solid.Companion.nav_counts(
               :brewery,
               %{"navigation" => "BreweryWeb.Navigation"},
               %{actor: Factory.user(:viewer), tenant: nil, context: %{}}
             )

    assert is_integer(n)
    assert unread == 0
    assert List.last(data["tree"])["external"]
    assert %{"hotkey" => "mod+k", "navigation" => true} = data["palette"]

    # Without an actor, the pages' reads are not allowed: only the other items.
    # (The router sends a signed-out visitor of any page, `/` too, to the
    # sign-in page; the Dashboard reads batches, so it needs a user too.)
    assert Enum.map(nav.(nil)["tree"], & &1["label"]) == ["PyroManiac docs"]
  end

  test "a signed-in user may open the pages; nobody else" do
    viewer = Factory.user(:viewer)

    for page <- [BatchesPage, BatchPage, RecipePage, TodayPage] do
      assert Authorization.authorized?(page, viewer)
      refute Authorization.authorized?(page, nil)
    end
  end

  test "`mix compile` writes the routes of the pages for the Solid app" do
    routes = File.read!("assets/src/pyro_maniac/routes.tsx")

    for path <- ["/batches", "/batches/:id", "/recipes/:id", "/today"] do
      assert routes =~ ~s(path: "#{path}")
    end

    assert routes =~ ~s(<BatchPage id={props.params.id ?? ""} />)
  end

  describe "the reads of Today, as a viewer" do
    setup do
      admin = Factory.user(:admin)
      recipe = Factory.recipe(admin, %{name: "Pale"})
      today = Date.utc_today()

      late =
        Factory.batch(admin, %{
          recipe: recipe,
          stage: :fermenting,
          brew_date: Date.add(today, -30),
          package_date: Date.add(today, -2)
        })

      planned = Factory.batch(admin, %{recipe: recipe, stage: :planned, brew_date: today})

      quality_test =
        Ash.create!(QualityTest, %{batch_id: late.id, kind: :gravity, passed: false},
          actor: admin
        )

      %{viewer: Factory.user(:viewer), late: late, planned: planned, quality_test: quality_test}
    end

    test "the tanks ready: the generic action of `:pm-call`, with the actor", %{viewer: viewer} do
      Ash.Seed.seed!(Brewery.Production.Tank, %{
        name: "FV-1",
        kind: :fermenter,
        capacity_l: 1000,
        status: :available
      })

      Ash.Seed.seed!(Brewery.Production.Tank, %{
        name: "FV-2",
        kind: :fermenter,
        capacity_l: 1000,
        status: :cleaning
      })

      assert {:ok, 1} =
               Brewery.Production.Tank
               |> Ash.ActionInput.for_action(:count_ready, %{}, actor: viewer)
               |> Ash.run_action()

      assert {:error, %Ash.Error.Forbidden{}} =
               Brewery.Production.Tank
               |> Ash.ActionInput.for_action(:count_ready, %{}, actor: nil)
               |> Ash.run_action()
    end

    test "the late batches, a page of at most 10", %{viewer: viewer, late: late} do
      page =
        Batch
        |> Ash.Query.for_read(:late, %{}, actor: viewer)
        |> Ash.Query.sort(:package_date)
        |> Ash.read!(page: [limit: 10])

      assert Enum.map(page.results, & &1.id) == [late.id]
    end

    test "the batches in production", %{viewer: viewer, late: late} do
      page =
        Batch
        |> Ash.Query.for_read(:read, %{}, actor: viewer)
        |> Ash.Query.filter(stage in [:brewing, :fermenting, :conditioning, :packaging])
        |> Ash.read!(page: [limit: 10])

      assert Enum.map(page.results, & &1.id) == [late.id]
    end

    test "the latest quality tests, with their batch", %{
      viewer: viewer,
      quality_test: quality_test,
      late: late
    } do
      page =
        QualityTest
        |> Ash.Query.for_read(:read, %{}, actor: viewer)
        |> Ash.Query.sort(tested_at: :desc)
        |> Ash.Query.load([:summary, :batch])
        |> Ash.read!(page: [limit: 5])

      assert [%{id: id, batch: %{id: batch_id}}] = page.results
      assert {id, batch_id} == {quality_test.id, late.id}
    end
  end
end
