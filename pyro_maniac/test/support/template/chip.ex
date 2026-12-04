defmodule PyroManiac.Fixtures.Chip do
  @moduledoc false
  # A chip of a ChipFilter.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_chip do
    description "A chip."
    guide("A member of a ChipFilter.")
    member_of(PyroManiac.Fixtures.ChipFilter)

    prop(:value, :string, required?: true, doc: "The id of the condition.")
    prop(:label, :string, required?: true, doc: "The text.")
    prop(:editable, :boolean, default: false, doc: "Whether it edits.")

    template(~PYRO"""
    <li data-value={value}>{label}</li>
    """)
  end
end
