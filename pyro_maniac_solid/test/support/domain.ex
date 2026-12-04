defmodule PyroManiac.Solid.Test.Domain do
  @moduledoc false
  use Ash.Domain,
    validate_config_inclusion?: false,
    extensions: [PyroManiac.Domain.Typescript]

  pyro_maniac_typescript do
    mode :auto
  end

  resources do
    resource PyroManiac.Solid.Test.Widget
    resource PyroManiac.Solid.Test.Staff
    resource PyroManiac.Solid.Test.Recipe
    resource PyroManiac.Solid.Test.Batch
    resource PyroManiac.Solid.Test.Category
    resource PyroManiac.Solid.Test.Keg
  end
end
