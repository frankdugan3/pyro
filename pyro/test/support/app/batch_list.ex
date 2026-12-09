defmodule Pyro.TestApp.BatchList do
  @moduledoc false
  # An app component that uses library components by their short names
  # and another app component by its alias. Each slot's `:let` gets the
  # caller's batches, with their fields beyond the library's item:
  # `SlotArgs`'s through the extension's `:app-source`, `Entries`'s through
  # `rows`.
  use Pyro.TestApp.UI, :component

  alias Pyro.TestApp.BatchRow

  @batch {:map, [id: :string, label: :string, name: :string, recipe: {:map, [name: :string]}]}

  component :batch_list do
    prop :batches, {:list, @batch}, default: []

    template ~PYRO"""
    <div>
      <SlotArgs :app-source={batches}>
        <:item :let={b}><BatchRow batch={b} /></:item>
      </SlotArgs>
      <Entries rows={batches}>
        <:col :let={r} id="name" label="Name">{r.name}</:col>
        <:col id="recipe" label="Recipe" numeric>-</:col>
      </Entries>
    </div>
    """
  end
end
