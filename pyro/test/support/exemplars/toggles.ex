defmodule Pyro.Exemplars.Toggles do
  @moduledoc false
  # `popover` and `disclosure`: the caller's `open` shows the panel, each
  # close sends `close`, and the search input (no `popovertarget`) gets
  # `aria-expanded` from the panel; the caller's `expanded` opens the
  # details, and only the user's own toggles send `toggle`.
  use Pyro.Component, design: "../design.json"

  component :ex_toggles do
    composite? true
    description "Popovers and disclosures that the caller owns."
    guide "An exemplar of `popover` and `disclosure`."

    prop :open, :boolean, doc: "When set, whether the panel shows."
    prop :expanded, :boolean, default: false, doc: "Whether the details are open."

    event :close, doc: "The panel closed."
    event :toggle, detail: [open: :boolean], doc: "The user opened or closed the details."

    popover on: :panel, open: :open, dismiss: :close, trigger: :search
    disclosure on: :details, open: :expanded, toggle: :toggle

    template ~PYRO"""
    <div>
      <input
        :part="search"
        type="text"
        role="combobox"
        aria-label="Search"
        aria-expanded="false"
        aria-controls={id_of(:panel)}
      />
      <div :part="panel" id={id_of(:panel)} popover="manual" role="listbox" aria-label="Results">
        Results
      </div>
      <details :part="details" open={expanded} :keep="open">
        <summary>More</summary>
        Content
      </details>
    </div>
    """

    stories do
      story :default do
        props expanded: true
        handles [:close, :toggle]
        part :panel
        part :details
      end
    end
  end
end
