defmodule Pyro.Exemplars.Handled do
  @moduledoc false
  # `handled?/1`: a feature that exists only when the caller handles its
  # event. `dismiss` is a click on a part (`on:`), `undo` an `emit` in the
  # template; both get their attr and prop.
  use Pyro.Component, design: "../design.json"

  component :ex_handled do
    description "Optional events."
    guide "An exemplar of `handled?/1`."

    prop :label, :string, default: "Saved", doc: "The text."
    event :dismiss, on: {:click, :dismiss}, doc: "The user dismissed it."
    event :undo, doc: "The user asked to undo."

    template ~PYRO"""
    <div>
      <span :part="label">{label}</span>
      <button :if={handled?(:undo)} :part="undo" type="button" :on-click={emit(:undo)}>Undo</button>
      <button :if={handled?(:dismiss)} :part="dismiss" type="button" aria-label="Dismiss">x</button>
    </div>
    """

    stories do
      story :default do
        no_part :undo
        no_part :dismiss
      end

      story :dismissible do
        handles [:dismiss]
        part :dismiss
        no_part :undo
      end

      story :undoable do
        handles [:undo]
        part :undo
        no_part :dismiss
      end
    end
  end
end
