defmodule Pyro.Exemplars.SrOnly do
  @moduledoc false
  # `:sr-only` on the root and on a part: the `data-pyro-sr-only` attribute;
  # `:sr-only={hide_label}` writes it when the boolean is true.
  use Pyro.Component, design: "../design.json"

  component :ex_sr_only do
    description "Hidden text."
    guide "An exemplar of `:sr-only`."

    prop :label, :string, default: "", doc: "The text."
    prop :hide_label, :boolean, default: false, doc: "When true, the label is visually hidden."

    template ~PYRO"""
    <div :sr-only role="status">
      <span :sr-only :part="hint">Warning:</span>
      <span :sr-only={hide_label} :part="label">{label}</span>
    </div>
    """

    stories do
      story :default do
        props label: "Saved"
        root tag: :div, attrs: [data_pyro_sr_only: true, role: "status"]
        part :hint
        text :label, "Saved"
      end

      story :hidden_label do
        props label: "Saved", hide_label: true
        text :label, "Saved"
      end
    end
  end
end
