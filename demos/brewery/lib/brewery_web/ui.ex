defmodule BreweryWeb.UI do
  @moduledoc """
  Brewery's app module (`PyroManiac.App`): its components and pages use the
  Pyro components by their short names, Ash in their templates, and
  Brewery's design. `mix compile` writes their Solid files to
  `assets/src/pyro_maniac` (with `routes.tsx`, the pages of the router).
  The templates read the user of the session as `actor`
  (`Brewery.Accounts.User`).

      defmodule BreweryWeb.BatchPage do
        use BreweryWeb.UI, :component
        ...
      end
  """
  use PyroManiac.App,
    libraries: [Pyro.Components],
    design: "assets/design.json",
    frameworks: [:solid],
    solid_output: "assets/src/pyro_maniac",
    actor: Brewery.Accounts.User
end
