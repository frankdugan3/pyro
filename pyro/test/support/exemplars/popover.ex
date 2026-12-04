defmodule Pyro.Exemplars.Popover do
  @moduledoc false
  # The native Popover API: `popovertarget` and `popover="auto"` open and
  # close the panel with no script. A controller's `update` shows or hides
  # it from a controlled `open`, and its native `toggle` emits `close`.
  use Pyro.Component, design: "../design.json"

  component :ex_popover do
    description "A popover."
    guide "An exemplar of the native Popover API and a controller's `update`."

    prop :open, :boolean, doc: "When set, whether the panel shows; the caller owns it."
    prop :label, :string, required?: true, doc: "The accessible name of the panel."
    event :close, doc: "The panel closed."
    controller "popover.ts", props: [:open], emits: [:close]

    template ~PYRO"""
    <div>
      <button type="button" :part="trigger" popovertarget={id_of(:panel)}>Open</button>
      <div
        :part="panel"
        id={id_of(:panel)}
        popover="auto"
        role="dialog"
        aria-label={label}
        :on-toggle={controller(:toggled)}
      >
        Content
      </div>
    </div>
    """

    stories do
      story :default do
        props label: "Filters"
        part :trigger
        part :panel
      end
    end
  end
end
