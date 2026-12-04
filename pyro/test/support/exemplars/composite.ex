defmodule Pyro.Exemplars.Composite do
  @moduledoc false
  # A root that is not one native control: no rest attributes in Solid.
  use Pyro.Component, design: "../design.json"

  component :ex_composite do
    description "A composite."
    guide "An exemplar of a composite root."
    composite? true

    prop :title, :string, required?: true, doc: "The title."
    slot :inner_block, doc: "The body."

    template ~PYRO"""
    <section>
      <h3 :part="title">{title}</h3>
      <div :part="body"><:slot /></div>
    </section>
    """

    stories do
      story :default do
        props title: "T"
        slots inner_block: "Body"
        text :title, "T"
        text :body, "Body"
      end
    end
  end
end
