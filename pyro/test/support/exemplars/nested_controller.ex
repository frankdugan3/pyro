defmodule Pyro.Exemplars.NestedController do
  @moduledoc false
  # A nested component's event bound to a function of this component's
  # controller (`:on-click={controller(:picked, n)}`), which gets the
  # child's detail (`{}` for none) and the values, and sends this
  # component's own event. Solid calls the function from the child's
  # callback; in LiveView the child dispatches a DOM event (`JS.dispatch`)
  # that the hook hands to it.
  use Pyro.Component, design: "../design.json"

  component :ex_nested_controller do
    description "Nested events to the controller."
    guide "An exemplar of a nested component's events bound to the controller."

    prop :lists, {:list, :integer}, default: [1, 2], doc: "The lists."
    event :pick, detail: [list: :integer], doc: "The user picked a list."
    event :undo, doc: "The user asked to undo."
    controller "nested_controller.ts", emits: [:pick, :undo]

    template ~PYRO"""
    <div>
      <Pyro.Exemplars.NativeRoot
        :for={n <- lists}
        :part="list"
        label="List"
        :on-click={controller(:picked, n)}
      />
      <Pyro.Exemplars.Handled :part="note" :on-undo={controller(:undone)} />
    </div>
    """

    stories do
      story :default do
        part :note
      end
    end
  end
end
