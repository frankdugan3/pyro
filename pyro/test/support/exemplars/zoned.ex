defmodule Pyro.Exemplars.Zoned do
  @moduledoc false
  # `zoned`: a date-time input with a canonical value (`Pyro.Zoned`). The
  # hidden input carries the UTC instant under the form's name; the
  # `datetime-local` control shows its wall time in `time_zone`, or the
  # page's zone. LiveView's hook fills the control (`phx-update="ignore"`);
  # Solid gives it `value`. An edit sends `input` and `change` with the UTC
  # value.
  use Pyro.Component, design: "../design.json"

  component :ex_zoned do
    description "A date-time input with a canonical UTC value."
    guide "An exemplar of `zoned`."

    prop :name, :string, doc: "The name of the value in the form."
    prop :value, :string, doc: "The value, a UTC instant or a naive date-time."
    prop :time_zone, :string, doc: "The zone of the wall time; the page's when nil."
    prop :kind, {:enum, [:instant, :naive]}, default: :instant, doc: "What the value is."

    event :input, detail: [value: :string], doc: "The user edits the value."
    event :change, detail: [value: :string], doc: "The user commits the value."

    zoned :canonical do
      value :value
      control :control
      time_zone :time_zone
      kind :kind
      emit [:input, :change]
    end

    template ~PYRO"""
    <div>
      <input :part="control" id={id_of(:control)} type="datetime-local" aria-label="When" step="60" />
      <span :if={time_zone != nil} :part="zone">{time_zone}</span>
      <input :part="canonical" type="hidden" name={name} value={value || ""} />
    </div>
    """

    stories do
      story :default do
        props name: "at", value: "2026-11-22T08:30:00Z", time_zone: "Europe/Berlin"
        part :control
        part :canonical
        text :zone, "Europe/Berlin"
      end

      story :browser_zone do
        props name: "at", value: "2026-11-22T08:30:00Z"
        no_part :zone
      end

      story :naive do
        props name: "at", value: "2026-11-22T09:30:00", kind: :naive
        part :canonical
      end
    end
  end
end
