defmodule Pyro.Exemplars.NestedEvents do
  @moduledoc false
  # An event of a nested component fired as this component's own: the
  # native click of one child and the named `dismiss` of another, each
  # also with a detail that the parent gives (`emit(:hide, how: :click)`).
  use Pyro.Component, design: "../design.json"

  component :ex_nested_events do
    description "Nested events."
    guide "An exemplar of events of nested components."

    event :reveal, doc: "The user asked to reveal it."
    event :close, doc: "The user closed it."
    event :hide, detail: [how: {:enum, [:click, :note]}], doc: "The user hid it."

    template ~PYRO"""
    <div>
      <Pyro.Exemplars.NativeRoot :part="reveal" label="Show" :on-click={emit(:reveal)} />
      <Pyro.Exemplars.Handled :part="note" label="Saved" :on-dismiss={emit(:close)} />
      <Pyro.Exemplars.NativeRoot :part="hide" label="Hide" :on-click={emit(:hide, how: :click)} />
      <Pyro.Exemplars.Handled :part="hide_note" label="Hidden" :on-dismiss={emit(:hide, how: :note)} />
    </div>
    """

    stories do
      story :default do
        part :reveal
        part :note
        part :hide
      end
    end
  end
end
