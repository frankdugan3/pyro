defmodule Pyro.Exemplars.Leaf do
  @moduledoc false
  # The component that `Pyro.Exemplars.Nested` nests.
  use Pyro.Component, design: "../design.json"

  component :ex_leaf do
    description "A nested leaf."
    guide "An exemplar that another exemplar nests."

    prop :size, {:enum, [:sm, :md, :lg]}, default: :md, reflect?: true, doc: "A wide enum."
    prop :text, :string, required?: true, text?: true, doc: "The text."

    template ~PYRO"""
    <i>{text}</i>
    """

    stories do
      story :default do
        props text: "leaf"
        root tag: :i, attrs: [data_size: "md"]
      end
    end
  end
end
