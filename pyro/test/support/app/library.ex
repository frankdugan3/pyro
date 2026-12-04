defmodule Pyro.TestApp.Library do
  @moduledoc false
  # The library of the fixture app (`Pyro.TestApp.UI`): exemplars whose
  # slots get the items of a collection.
  use Pyro.Library,
    design: "../design.json",
    components: [Pyro.Exemplars.SlotArgs, Pyro.Exemplars.Entries, Pyro.Exemplars.Collection]

  description "The exemplars that the fixture app uses."
  guide "A test library."
  npm_scope "@exemplars"
end

defmodule Pyro.TestApp.OtherLibrary do
  @moduledoc false
  # A second library, which has `Entries` too: the short name `<Entries>`
  # is ambiguous across both.
  use Pyro.Library,
    design: "../design.json",
    components: [Pyro.Exemplars.Entries, Pyro.Exemplars.Leaf]

  description "Another library."
  guide "A test library."
  npm_scope "@other"
end
