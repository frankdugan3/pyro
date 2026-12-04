defmodule Pyro.Exemplars.ConceptDefaults do
  @moduledoc false
  # `concept_defaults`: the default of a prop that a concept adds, for one
  # component (here `variant: :ghost` instead of the design's `solid`).
  use Pyro.Component, design: "../design.json"

  component :ex_concept_defaults do
    description "Concept defaults."
    guide "An exemplar of `concept_defaults`."
    concept_defaults variant: :ghost

    template ~PYRO"""
    <button type="button" :concept={control(variant, intent)} aria-label="Close">x</button>
    """

    stories do
      story :default do
        root attrs: [data_variant: "ghost", data_intent: "neutral"]
      end

      story :solid do
        props variant: :solid
        root attrs: [data_variant: "solid"]
      end
    end
  end
end
