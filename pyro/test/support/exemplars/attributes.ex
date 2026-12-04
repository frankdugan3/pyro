defmodule Pyro.Exemplars.Attributes do
  @moduledoc false
  # Every attribute kind: boolean, ARIA true/false, ARIA true-or-absent,
  # optional string, number, reflected enum and boolean.
  use Pyro.Component, design: "../design.json"

  component :ex_attributes do
    description "The attribute kinds."
    guide "An exemplar of the attribute lowering."

    prop :label, :string, doc: "An optional string."
    prop :busy, :boolean, default: false, reflect?: true, doc: "A reflected boolean."
    prop :pressed, :boolean, doc: "An optional boolean."
    prop :count, :integer, doc: "An optional number."
    prop :tone, {:enum, [:calm, :loud]}, default: :calm, reflect?: true, doc: "A reflected enum."

    template ~PYRO"""
    <span
      role="group"
      title={label}
      aria-label={label}
      aria-busy={busy}
      aria-pressed={pressed}
      inert={busy}
      tabindex={count}
      data-extra="x"
    >{label}</span>
    """

    stories do
      story :default do
        props label: "Plain"

        root tag: :span,
             attrs: [role: "group", title: "Plain", data_tone: "calm", data_extra: "x"]

        no_attr :aria_busy
        no_attr :aria_pressed
        no_attr :data_busy
      end

      story :busy do
        props label: "Busy", busy: true, pressed: false, count: 2, tone: :loud

        root attrs: [
               aria_busy: "true",
               aria_pressed: "false",
               inert: true,
               tabindex: "2",
               data_busy: true,
               data_tone: "loud"
             ]
      end
    end
  end
end
