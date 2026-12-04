defmodule BreweryWeb.Navigation do
  @moduledoc false
  # The pages of BreweryWeb.UI (`page` items: their route and
  # `authorize_with` come from the page), and the docs.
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
    end

    item :reports do
      label("Reports")
      page BreweryWeb.ReportsPage
      icon :chart
    end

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

    item :shipments do
      label("Shipments")
      page BreweryWeb.ShipmentsPage
      icon :truck
    end

    item :ingredients do
      label("Ingredients")
      page BreweryWeb.IngredientsPage
      icon :grain
    end

    item :ingredient_categories do
      label("Ingredient categories")
      page BreweryWeb.IngredientCategoriesPage
      icon :list
    end

    item :cellar do
      label("Cellar")
      page BreweryWeb.CellarPage
      icon :list
    end

    item :quality_tests do
      label("Quality tests")
      page BreweryWeb.QualityTestsPage
      icon :flask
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
  end
end
