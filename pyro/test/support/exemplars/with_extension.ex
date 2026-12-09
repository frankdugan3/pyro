defmodule Pyro.Exemplars.WithExtension do
  @moduledoc false
  # The directives of a template extension (`Pyro.Test.Extension`):
  # `:t-greet` fills the nested leaf's `text`, `:t-as` declares the
  # template-wide binding `count`, which the text reads before the node
  # that declares it, and `:t-keymap` has a syntax of its own. Solid lowers
  # them all; LiveView does not lower `:t-as` and `:t-keymap`, so this exemplar
  # is Solid's only (pyro's exemplar test checks LiveView's error).
  use Pyro.Component, design: "../design.json", template_extensions: [Pyro.Test.Extension]

  component :ex_with_extension do
    description "Directives of a template extension."
    guide "An exemplar of the template extension API."

    prop :name, :string, required?: true, doc: "The name to greet."
    prop :noun, :string, default: "page", doc: "The noun of the keys' help."

    template ~PYRO"""
    <div :t-keymap="
      PageDown -> count + 1  # Next {noun}
      PageUp   -> count - 1  # Previous {noun}
    ">
      <b>{count}</b>
      <Pyro.Exemplars.Leaf :t-greet={name} :t-as="count" />
    </div>
    """

    stories do
      story :default do
        props name: "Ada"
        root tag: :div, attrs: [aria_keyshortcuts: "PageDown PageUp"]
      end
    end
  end
end
