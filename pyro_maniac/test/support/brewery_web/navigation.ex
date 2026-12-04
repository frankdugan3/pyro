defmodule BreweryWeb.Navigation do
  @moduledoc false

  use PyroManiac.Navigation

  def lab?(actor), do: match?(%{lab?: true}, actor)

  nav do
    item :home do
      path "/"
      module BreweryWeb.HomeLive
      image "/images/logo.svg"
      image_alt "Acme Brewery"
    end

    group :brewery do
      label "Brewery"
      icon :beer

      item :recipes do
        page BreweryWeb.RecipeLive
        icon :recipe
      end

      item :batches do
        page BreweryWeb.BatchLive
        icon :batch

        count Brewery.Batch do
          filter expr(status == :planned)
          label "planned"
        end
      end

      # Only the lab opens the quality tests (`page_allowed?`).
      item :quality_tests do
        page BreweryWeb.QualityTestLive
        icon :check
        authorizer &BreweryWeb.Navigation.lab?/1
      end
    end

    group :inventory do
      label "Inventory"
      icon :grain

      item :ingredients do
        path "/ingredients"
        module BreweryWeb.IngredientLive
      end

      item :suppliers do
        path "/suppliers"
        module BreweryWeb.SupplierLive
      end
    end

    group :team do
      label "Team"
      icon :users

      item :staff do
        path "/staff"
        module BreweryWeb.StaffLive
      end
    end

    item :docs do
      href "https://docs.example.com"
      label "Docs"
      icon :book
    end
  end
end
