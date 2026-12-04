defmodule Pyro.Exemplars.MountFocus do
  @moduledoc false
  # The focus after the first render (`focus_on_mount`, by a prop), and a
  # popover's `toggle` with its new state (`detail(:open)`): closing the
  # panel closes its open part.
  use Pyro.Component, design: "../design.json"

  component :ex_mount_focus do
    composite? true
    description "An editor that takes the focus, with a panel."
    guide "An exemplar of `focus_on_mount` and `:on-toggle`."

    prop :name, :string, doc: "The name; without it, the search takes the focus."

    state :more, :boolean, default: false, doc: "Whether the panel shows more."

    action :show_more do
      set :more, true
    end

    action :toggled do
      arg :open, :boolean
      guard not open
      set :more, false
    end

    focus_on_mount :search, when: name == nil
    focus_on_mount :name_input, when: name != nil

    template ~PYRO"""
    <div>
      <input :part="search" type="search" aria-label="Search" />
      <input :part="name_input" type="text" aria-label="Name" value={name} />
      <button :part="open" type="button" popovertarget={id_of(:panel)}>Open</button>
      <div :part="panel" id={id_of(:panel)} popover="auto" :on-toggle={toggled(detail(:open))}>
        <button :part="more" type="button" aria-expanded={more} :on-click={show_more()}>More</button>
      </div>
    </div>
    """

    stories do
      story :default do
        part :search
      end

      story :named do
        props name: "IPA"
        part :name_input
      end
    end
  end
end
