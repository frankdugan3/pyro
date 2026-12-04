defmodule Pyro.Exemplars.Nested do
  @moduledoc false
  # A nested component, an enum passed to a wider enum, `:part` on a nested
  # root through its rest attributes, and a narrowed optional prop.
  use Pyro.Component, design: "../design.json"

  component :ex_nested do
    description "A nested component."
    guide "An exemplar of nesting."

    prop :size, {:enum, [:sm, :md]}, default: :sm, doc: "A narrow enum."
    prop :note, :string, doc: "An optional text."

    template ~PYRO"""
    <div>
      <Pyro.Exemplars.Leaf :part="leaf" size={size} text="fixed" />
      <Pyro.Exemplars.Leaf :if={note != nil} :part="note" text={note} />
    </div>
    """

    stories do
      story :default do
        part :leaf
        no_part :note
        renders Pyro.Exemplars.Leaf
      end

      story :note do
        props note: "hi", size: :md
        text :note, "hi"
      end
    end
  end
end
