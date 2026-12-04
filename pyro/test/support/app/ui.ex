defmodule Pyro.TestApp.UI do
  @moduledoc false
  # The fixture app: its components (`Pyro.TestApp.*`) use the exemplars
  # of `Pyro.TestApp.Library` by their short names, and its own design
  # (prefix `brew`).
  use Pyro.App,
    libraries: [Pyro.TestApp.Library],
    design: "./design.json",
    frameworks: [:solid],
    solid_output: "tmp/test_app/solid",
    template_extensions: [Pyro.TestApp.Extension]
end
