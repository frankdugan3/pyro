defmodule Pyro.Exemplars.State do
  @moduledoc false
  # `state` and `action`: Solid keeps the state in a signal; LiveView renders
  # the first paint from the default and runs the action in a colocated
  # hook, which owns the attributes that read the state.
  use Pyro.Component, design: "../design.json"

  component :ex_state do
    description "State."
    guide "An exemplar of state and actions."

    event :toggle, detail: [open: :boolean], doc: "The user opened or closed it."
    state :own_open, :boolean, default: true, doc: "Whether the content shows."

    action :toggle do
      set :own_open, not own_open
      emit :toggle, open: own_open
    end

    template ~PYRO"""
    <div>
      <button
        type="button"
        :part="toggle"
        aria-expanded={own_open}
        aria-controls={id_of(:content)}
        :on-click={toggle()}
      >Toggle</button>
      <div :part="content" id={id_of(:content)} hidden={not own_open}>Content</div>
    </div>
    """

    stories do
      story :default do
        text :toggle, "Toggle"
        text :content, "Content"
      end
    end
  end
end
