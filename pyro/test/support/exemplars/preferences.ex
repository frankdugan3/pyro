defmodule Pyro.Exemplars.Preferences do
  @moduledoc false
  # `preferences()`, the design's preferences as a list of maps, and
  # `msg(key)`, a message by a string key. LiveView gets `preferences/0`
  # and `message/1` in the module; Solid a constant and a `message` switch.
  use Pyro.Component, design: "../design.json"

  component :ex_preferences do
    description "Preferences."
    guide "An exemplar of `preferences()` and `msg(key)`."

    messages do
      message :theme, "Theme", doc: "A preference."
      message :light, "Light", doc: "A value."
      message :dark, "Dark", doc: "A value."
      message :system, "System", doc: "A value."
      message :density, "Density", doc: "A preference."
      message :comfortable, "Comfortable", doc: "A value."
      message :compact, "Compact", doc: "A value."
      message :contrast, "Contrast", doc: "A preference."
      message :standard, "Standard", doc: "A value."
      message :more, "More", doc: "A value."
    end

    template ~PYRO"""
    <dl>
      <div :for={pref <- preferences()} :part="preference" data-attribute={pref.attribute}>
        <dt :part="name">{msg(pref.name)}</dt>
        <dd :for={value <- pref.values} :part="value">{msg(value)}</dd>
      </div>
    </dl>
    """

    stories do
      story :default do
        text :name, "Theme"
        text :value, "Light"
      end
    end
  end
end
