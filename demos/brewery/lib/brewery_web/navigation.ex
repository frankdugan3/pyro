defmodule BreweryWeb.Navigation do
  @moduledoc false
  # The pages of BreweryWeb.UI (`page` items: their route and
  # `authorize_with` come from the page), by the work of the brewery: the
  # production, the inventory, the sales and the team (a group shows only
  # with an item that the user may open: the team is for the managers);
  # and the command palette's commands, the lists that the brewery opens
  # every day, already filtered.
  use PyroManiac.Navigation

  nav do
    item :dashboard do
      label("Dashboard")
      page BreweryWeb.DashboardPage
      icon :home
    end

    item :today do
      label("Today")
      page BreweryWeb.TodayPage
      icon :calendar

      # The actor's unread notifications (their `:unread` read).
      count Brewery.Production.Notification do
        label "unread"
        decoration :info
      end
    end

    item :reports do
      label("Reports")
      page BreweryWeb.ReportsPage
      icon :chart
    end

    group :production do
      label("Production")
      icon :beer

      item :batches do
        label("Batches")
        page BreweryWeb.BatchesPage
        icon :beer

        count Brewery.Production.Batch do
          filter expr(late?)
          label "late"
          decoration :warning
        end
      end

      item :recipes do
        label("Recipes")
        page BreweryWeb.RecipesPage
        icon :book
      end

      item :cellar do
        label("Cellar")
        page BreweryWeb.CellarPage
        icon :list
      end

      item :tanks do
        label("Tanks")
        page BreweryWeb.TanksPage
        icon :tank
      end

      item :quality_tests do
        label("Quality tests")
        page BreweryWeb.QualityTestsPage
        icon :flask
      end
    end

    group :inventory do
      label("Inventory")
      icon :package

      item :ingredients do
        label("Ingredients")
        page BreweryWeb.IngredientsPage
        icon :grain
      end

      item :ingredient_categories do
        label("Ingredient categories")
        page BreweryWeb.IngredientCategoriesPage
        icon :tag
      end

      item :suppliers do
        label("Suppliers")
        page BreweryWeb.SuppliersPage
        icon :box
      end
    end

    group :sales do
      label("Sales")
      icon :truck

      item :shipments do
        label("Shipments")
        page BreweryWeb.ShipmentsPage
        icon :truck

        # The approval queue: "0" tells that nothing waits (a late batch or
        # an unread notification shows only when there is one).
        count Brewery.Production.Shipment do
          filter expr(status == :awaiting_approval)
          label "to approve"
          show_zero? true
        end
      end

      item :customers do
        label("Customers")
        page BreweryWeb.CustomersPage
        icon :user
      end
    end

    group :team do
      label("Team")
      icon :users

      item :staff do
        label("Staff")
        page BreweryWeb.StaffPage
        icon :users
      end
    end

    item :docs do
      label("PyroManiac docs")
      href("https://github.com/frankdugan3/pyro_maniac")
      icon :external
      decoration(:info)
    end
  end

  command_palette do
    hotkey("mod+k")
    placeholder("Search pages and commands…")

    command :late_batches do
      label("Late batches")
      description("The batches not packaged on their planned day.")
      group("Production")
      keywords(["overdue", "delay"])
      icon :clock
      page BreweryWeb.BatchesPage
      path "/batches?f[q][late]="
    end

    command :brew_schedule do
      label("Brew schedule")
      description("The batches on the schedule, from the brew day to the packaging.")
      group("Production")
      keywords(["plan", "gantt"])
      icon :gantt
      page BreweryWeb.BatchesPage
      path "/batches?view=schedule"
    end

    command :day_plan do
      label("Day plan of the cellar")
      description("The tasks of the cellar by the hour, for each person.")
      group("Production")
      keywords(["tasks", "hours"])
      icon :calendar
      page BreweryWeb.CellarPage
      path "/cellar?view=day_plan"
    end

    command :new_recipe do
      label("New recipe")
      description("A recipe, in steps.")
      group("Production")
      keywords(["beer", "create"])
      icon :plus
      page BreweryWeb.NewRecipePage
    end

    command :low_stock do
      label("Ingredients low in stock")
      description("The ingredients under their reorder level.")
      group("Inventory")
      keywords(["reorder", "order"])
      icon :package
      page BreweryWeb.IngredientsPage
      path "/ingredients?f[q][low]="
    end

    command :to_approve do
      label("Shipments to approve")
      description("The shipments that wait for an approval.")
      group("Sales")
      keywords(["approval", "orders"])
      icon :check
      page BreweryWeb.ShipmentsPage
      path "/shipments?f[q][to_approve]="
    end

    command :new_shipment do
      label("New shipment")
      description("A shipment to a customer, with its lines.")
      group("Sales")
      keywords(["order", "delivery"])
      icon :truck
      page BreweryWeb.NewShipmentPage
    end
  end
end
