defmodule Pyro.Exemplars.FormValues do
  @moduledoc false
  # Controlled values: a control's `value` or `checked` is the caller's.
  # Solid writes the property, and after a handled change sets it back
  # when the caller did not take the change (`onFlush`); LiveView renders
  # the attributes, and its hook shows them again once the server has
  # answered a `change`. A select takes `value` too (Solid's property;
  # LiveView's options say `selected`), and `target_checked()` reads a
  # checkbox.
  use Pyro.Component, design: "../design.json"

  component :ex_form_values do
    composite? true
    description "Controls with caller-owned values."
    guide "An exemplar of controlled values."

    prop :value, :string, doc: "The text; without it, the text is the user's."
    prop :choice, {:enum, [:a, :b]}, default: :a, doc: "The chosen option."
    prop :on, :boolean, default: false, doc: "Whether the box is checked."

    event :input, detail: [value: :string], doc: "The user typed."
    event :choose, detail: [value: :string], doc: "The user chose an option."
    event :toggle, detail: [checked: :boolean], doc: "The user checked or unchecked the box."

    template ~PYRO"""
    <div>
      <input
        :part="text"
        type="text"
        aria-label="Text"
        value={value}
        :on-input={emit(:input, value: target_value())}
      />
      <select
        :part="choice"
        aria-label="Choice"
        value={choice}
        :on-change={emit(:choose, value: target_value())}
      >
        <option value="a" selected={choice == :a}>A</option>
        <option value="b" selected={choice == :b}>B</option>
      </select>
      <input
        :part="toggle"
        type="checkbox"
        aria-label="On"
        checked={on}
        :on-change={emit(:toggle, checked: target_checked())}
      />
    </div>
    """

    stories do
      story :default do
        props value: "Ada", choice: :b, on: true
        part :text
      end

      story :uncontrolled do
        part :choice
      end
    end
  end
end
