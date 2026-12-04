defmodule Brewery.Production.StaffRole do
  @moduledoc "The job of a member of the staff."
  use Ash.Type.Enum,
    values: [
      brewer: [label: "Brewer", description: "Brews the batches."],
      cellar: [label: "Cellar", description: "Runs the fermentation and the conditioning."],
      quality: [label: "Quality", description: "Tests the batches."],
      sales: [label: "Sales", description: "Sells and ships the beer."],
      manager: [label: "Manager", description: "Plans the production."]
    ]
end

defmodule Brewery.Production.IngredientKind do
  @moduledoc "The kind of an ingredient."
  use Ash.Type.Enum,
    values: [
      malt: [label: "Malt"],
      hop: [label: "Hop"],
      yeast: [label: "Yeast"],
      adjunct: [label: "Adjunct"],
      water_agent: [label: "Water agent"]
    ]
end

defmodule Brewery.Production.Unit do
  @moduledoc "A unit of a quantity."
  use Ash.Type.Enum,
    values: [
      kg: [label: "kg"],
      g: [label: "g"],
      l: [label: "L"],
      ml: [label: "mL"],
      pkg: [label: "pkg"]
    ]
end

defmodule Brewery.Production.Addition do
  @moduledoc "When an ingredient goes in."
  use Ash.Type.Enum,
    values: [
      mash: [label: "Mash"],
      boil: [label: "Boil"],
      whirlpool: [label: "Whirlpool"],
      fermentation: [label: "Fermentation"],
      dry_hop: [label: "Dry hop"]
    ]
end

defmodule Brewery.Production.BeerStyle do
  @moduledoc "The style of a beer."
  use Ash.Type.Enum,
    values: [
      ipa: [label: "IPA"],
      hazy_ipa: [label: "Hazy IPA"],
      pale_ale: [label: "Pale ale"],
      pilsner: [label: "Pilsner"],
      lager: [label: "Lager"],
      stout: [label: "Stout"],
      porter: [label: "Porter"],
      wheat: [label: "Wheat"],
      saison: [label: "Saison"],
      sour: [label: "Sour"]
    ]
end

defmodule Brewery.Production.BatchStage do
  @moduledoc "The stage of a batch in the production: the lanes of the board."
  use Ash.Type.Enum,
    values: [
      planned: [label: "Planned"],
      brewing: [label: "Brewing"],
      fermenting: [label: "Fermenting"],
      conditioning: [label: "Conditioning"],
      packaging: [label: "Packaging"],
      complete: [label: "Complete"],
      dumped: [label: "Dumped"]
    ]
end

defmodule Brewery.Production.TankKind do
  @moduledoc "The kind of a vessel."
  use Ash.Type.Enum,
    values: [
      mash_tun: [label: "Mash tun"],
      kettle: [label: "Kettle"],
      fermenter: [label: "Fermenter"],
      brite: [label: "Brite tank"]
    ]
end

defmodule Brewery.Production.TankStatus do
  @moduledoc "The state of a vessel."
  use Ash.Type.Enum,
    values: [
      available: [label: "Available"],
      in_use: [label: "In use"],
      cleaning: [label: "Cleaning"],
      maintenance: [label: "Maintenance"]
    ]
end

defmodule Brewery.Production.TestKind do
  @moduledoc "The kind of a quality test."
  use Ash.Type.Enum,
    values: [
      gravity: [label: "Gravity"],
      ph: [label: "pH"],
      abv: [label: "ABV"],
      sensory: [label: "Sensory"],
      micro: [label: "Microbiology"]
    ]
end

defmodule Brewery.Production.CustomerKind do
  @moduledoc "The kind of a customer."
  use Ash.Type.Enum,
    values: [
      taproom: [label: "Taproom"],
      restaurant: [label: "Restaurant"],
      retailer: [label: "Retailer"],
      distributor: [label: "Distributor"]
    ]
end

defmodule Brewery.Production.Carrier do
  @moduledoc "How a shipment travels."
  use Ash.Type.Enum,
    values: [
      truck: [label: "Our truck"],
      courier: [label: "Courier"],
      pickup: [label: "Pickup"]
    ]
end

defmodule Brewery.Production.Priority do
  @moduledoc "The priority of a task."
  use Ash.Type.Enum,
    values: [
      low: [label: "Low"],
      normal: [label: "Normal"],
      high: [label: "High"],
      urgent: [label: "Urgent"]
    ]
end
