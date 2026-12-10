defmodule PyroManiac.Fixtures.Brew do
  @moduledoc false
  # The resources of the tests of `PyroManiac.Template.Ash`: a small
  # brewery with AshTypescript RPC actions (`mode :auto`), as an app's
  # resources have them.
  use Ash.Domain,
    extensions: [PyroManiac.Domain.Typescript],
    validate_config_inclusion?: false

  pyro_maniac_typescript do
    mode :auto
  end

  resources do
    resource PyroManiac.Fixtures.Brew.Recipe
    resource PyroManiac.Fixtures.Brew.Staff
    resource PyroManiac.Fixtures.Brew.Batch
    resource PyroManiac.Fixtures.Brew.QualityTest
    resource PyroManiac.Fixtures.Brew.FilterPreset
    resource PyroManiac.Fixtures.Brew.Unsaved
    resource PyroManiac.Fixtures.Brew.Blob
    resource PyroManiac.Fixtures.Brew.Attachment
    resource PyroManiac.Fixtures.Brew.StampedAttachment
    resource PyroManiac.Fixtures.Brew.Tasting
    resource PyroManiac.Fixtures.Brew.Task
    resource PyroManiac.Fixtures.Brew.Chore
    resource PyroManiac.Fixtures.Brew.Taster
    resource PyroManiac.Fixtures.Brew.TasterCard
    resource PyroManiac.Fixtures.Brew.TasterRecipe
    resource PyroManiac.Fixtures.Brew.Cellar
    resource PyroManiac.Fixtures.Brew.Supplier
    resource PyroManiac.Fixtures.Brew.SupplierAddress
    resource PyroManiac.Fixtures.Brew.Fermentation
  end
end
