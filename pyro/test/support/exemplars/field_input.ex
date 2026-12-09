defmodule Pyro.Exemplars.FieldInput do
  @moduledoc false
  # `field`: the root's children go into the frame, which takes the label,
  # `required`, `hide_label`, the `description` slot and the errors; the
  # control gets its id, `aria-invalid` and `aria-describedby`, which also
  # names the unit (`also`) while it renders. With `view`, the value shows
  # as text in its view component instead (`view:`, `display:`).
  use Pyro.Component, design: "../design.json"

  component :ex_field_input do
    composite? true
    description "An input in its field."
    guide "An exemplar of `field`."

    prop :label, :string, required?: true, doc: "The label."
    prop :value, :string, doc: "The value."
    prop :unit, :string, doc: "The unit after the value."
    prop :errors, {:list, :string}, default: [], doc: "The errors."
    prop :required, :boolean, default: false, doc: "Whether the form needs a value."
    prop :hide_label, :boolean, default: false, doc: "Whether the label is hidden."
    slot :description, doc: "The help text."

    field :control do
      frame Pyro.Exemplars.FieldFrame
      also [:unit]
      view Pyro.Exemplars.FieldValue

      display do
        if value != nil and unit != nil, do: value <> " " <> unit, else: value
      end
    end

    template ~PYRO"""
    <div>
      <input :part="control" value={value} required={required} />
      <span :if={unit != nil} :part="unit">{unit}</span>
    </div>
    """

    stories do
      story :default do
        props label: "Email", value: "ada@example.com"
        part :control
        renders Pyro.Exemplars.FieldFrame
      end

      story :errors do
        props label: "Email", value: "ada", errors: ["is invalid"], required: true
        slots description: "We send the receipt here."
        part :control
      end

      story :view do
        props label: "Volume", value: "1200", unit: "l", view: true
        no_part :control
        renders Pyro.Exemplars.FieldValue
      end

      story :unit do
        props label: "Volume", value: "1200", unit: "l"
        part :unit
        text :unit, "l"
      end
    end
  end
end
