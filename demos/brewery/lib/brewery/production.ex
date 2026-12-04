defmodule Brewery.Production do
  @moduledoc false
  use Ash.Domain,
    otp_app: :brewery,
    extensions: [PyroManiac.Domain.Typescript]

  pyro_maniac_typescript do
    mode :auto
  end

  resources do
    resource Brewery.Production.Staff
    resource Brewery.Production.Supplier
    resource Brewery.Production.IngredientCategory
    resource Brewery.Production.Ingredient
    resource Brewery.Production.Recipe
    resource Brewery.Production.RecipeIngredient
    resource Brewery.Production.Tank
    resource Brewery.Production.Batch
    resource Brewery.Production.QualityTest
    resource Brewery.Production.Customer
    resource Brewery.Production.Shipment
    resource Brewery.Production.ShipmentLine
    resource Brewery.Production.ShipmentTransition
    resource Brewery.Production.CellarStage
    resource Brewery.Production.CellarTask
    resource Brewery.Production.FilterPreset
    resource Brewery.Production.StorageBlob
    resource Brewery.Production.StorageAttachment
    resource Brewery.Production.Batch.Version
    resource Brewery.Production.Comment
    resource Brewery.Production.Notification
    resource Brewery.Production.ExportFile
  end

  domain do
    description "The production of the brewery: recipes, ingredients, batches, tanks, quality, and shipments."
  end
end
