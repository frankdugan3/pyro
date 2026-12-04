defmodule Pyro.TestApp.BatchRow do
  @moduledoc false
  # An app component: no docs, a style in the app's design.
  use Pyro.TestApp.UI, :component

  component :batch_row do
    prop :batch, {:map, [id: :string, name: :string, recipe: {:map, [name: :string]}]},
      required?: true

    template ~PYRO"""
    <p>{batch.name} <span :part="recipe">{batch.recipe.name}</span></p>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    [part~="recipe"] {
      font-weight: bold;
    }
    """
  end
end
