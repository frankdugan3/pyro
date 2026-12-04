defmodule Pyro.Exemplars.ZonedPage do
  @moduledoc false
  # `zoned` without a `time_zone` prop: the control shows the wall time in
  # the page's zone (`Pyro.Locale`). LiveView's first render uses it, and
  # the root carries it (`data-page-zone`) for the hook; Solid reads it
  # from `useLocale()`.
  use Pyro.Component, design: "../design.json"

  component :ex_zoned_page do
    description "A date-time input in the page's zone."
    guide "An exemplar of `zoned` without a zone prop."

    prop :name, :string, doc: "The name of the value in the form."
    prop :value, :string, doc: "The value, a UTC instant."

    event :change, detail: [value: :string], doc: "The user commits the value."

    zoned :canonical do
      value :value
      control :control
      emit :change
    end

    template ~PYRO"""
    <div>
      <input :part="control" id={id_of(:control)} type="datetime-local" aria-label="When" step="60" />
      <input :part="canonical" type="hidden" name={name} value={value || ""} />
    </div>
    """

    stories do
      story :default do
        time_zone "Europe/Berlin"
        props name: "at", value: "2026-11-22T08:30:00Z"
        part :control
        part :canonical
      end
    end
  end
end
