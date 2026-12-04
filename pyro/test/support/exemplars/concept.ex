defmodule Pyro.Exemplars.Concept do
  @moduledoc false
  # A concept on the root and a literal concept on a part.
  use Pyro.Component, design: "../design.json"

  component :ex_concept do
    description "Concepts."
    guide "An exemplar of concepts."

    prop :size, {:enum, [:sm, :md]}, default: :md, reflect?: true, doc: "The size."

    template ~PYRO"""
    <div :concept={control(variant, intent, size)}>
      <button type="button" :part="close" :concept={control(:ghost)} aria-label="Close">x</button>
    </div>
    """

    stories do
      story :default do
        root attrs: [data_variant: "solid", data_intent: "neutral", data_size: "md"]
        part :close
      end

      story :destroy do
        props intent: :destroy, variant: :outline, size: :sm
        root attrs: [data_intent: "destroy"]
      end
    end
  end
end
