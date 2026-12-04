defmodule Pyro.Exemplars.Roving do
  @moduledoc false
  # `roving`: the arrows, Home and End move the focus among the items of a
  # part (here the `item` parts of the list), generated as a controller.
  use Pyro.Component, design: "../design.json"

  component :ex_roving do
    description "Roving focus."
    guide "An exemplar of roving focus."

    roving :items do
      on :list
      items :item
    end

    template ~PYRO"""
    <div>
      <div :part="list" role="toolbar" aria-label="Tools">
        <button :for={i <- 1..3} type="button" :part="item">{i}</button>
      </div>
    </div>
    """

    stories do
      story :default do
        part :list
      end
    end
  end
end
