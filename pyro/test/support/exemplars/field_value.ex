defmodule Pyro.Exemplars.FieldValue do
  @moduledoc false
  # The value of an input in view mode (`field view:`): its label and its
  # text, as `Pyro.Components.Value` shows them.
  use Pyro.Component, design: "../design.json"

  component :ex_field_value do
    description "A value in view mode."
    guide "An exemplar of the component that `field view:` shows."

    prop :label, :string, required?: true, doc: "The label."
    prop :value, :string, doc: "The value as text."
    prop :hide_label, :boolean, default: false, doc: "Whether the label is hidden."
    prop :masked, :boolean, default: false, doc: "Whether the value is hidden."

    template ~PYRO"""
    <dl>
      <dt :part="label" :sr-only={hide_label}>{label}</dt>
      <dd :part="text">{if masked, do: "••••", else: value}</dd>
    </dl>
    """

    stories do
      story :default do
        props label: "Volume", value: "1200 l"
        text :text, "1200 l"
      end
    end
  end
end
