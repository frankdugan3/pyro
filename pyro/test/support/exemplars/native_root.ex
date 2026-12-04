defmodule Pyro.Exemplars.NativeRoot do
  @moduledoc false
  # A native control as the root: native events and the rest attributes.
  use Pyro.Component, design: "../design.json"

  component :ex_native_root do
    description "A native root."
    guide "An exemplar of a native root."

    prop :label, :string, required?: true, doc: "The text."
    event :click, native: true, doc: "The user pressed it."

    template ~PYRO"""
    <button type="button">{label}</button>
    """

    stories do
      story :default do
        props label: "Go"
        root tag: :button, attrs: [type: "button"]
      end
    end
  end
end
