defmodule Pyro.Exemplars.Guards do
  @moduledoc false
  # Shared guards as options, with no controller: `read_only` keeps the
  # value of the checkboxes, radios and selects while its prop is true
  # (Solid guards in their handlers, LiveView in the hook); `picker` opens a
  # date input's picker from the button beside it (`Pyro.Picker`); and
  # `indeterminate={...}` is a DOM property (Solid's `prop:indeterminate`;
  # LiveView's hook sets it from `data-indeterminate`, which both render).
  use Pyro.Component, design: "../design.json"

  component :ex_guards do
    description "Guards."
    guide "An exemplar of `read_only`, `picker` and `indeterminate`."
    read_only :read_only
    picker :open

    prop :read_only, :boolean, default: false, reflect?: true, doc: "When true, nothing changes."
    prop :mixed, :boolean, default: false, doc: "The mixed state of the box."

    template ~PYRO"""
    <div>
      <input :part="box" type="checkbox" aria-label="All" indeterminate={mixed} />
      <select :part="size" aria-label="Size">
        <option value="s">S</option>
        <option value="m">M</option>
      </select>
      <span :part="date_box">
        <button :part="open" type="button" tabindex="-1" aria-label="Open">o</button>
        <input :part="date" type="date" aria-label="Day" />
      </span>
    </div>
    """

    stories do
      story :default do
        part :box
        part :open
      end

      story :read_only do
        props read_only: true, mixed: true
        root attrs: [data_read_only: true]
      end
    end
  end
end
