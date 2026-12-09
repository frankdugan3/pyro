defmodule Pyro.Exemplars.StateMessages do
  @moduledoc false
  # Messages and strings in attributes that read a state: LiveView's hook
  # sets them, with the messages that the server renders in the root's
  # `data-messages` (a text, a text with a variable, a plural), and an
  # `aria-*` attribute with a string value keeps it (`"false"` is not
  # `"true"`).
  use Pyro.Component, design: "../design.json"

  component :ex_state_messages do
    description "Messages that follow a state."
    guide "An exemplar of messages in state-driven attributes."

    prop :page, :integer, default: 1, doc: "A page."
    prop :count, :integer, default: 1, doc: "A count."

    state :own_open, :boolean, default: true, doc: "Whether the content shows."

    action :toggle do
      set :own_open, not own_open
    end

    messages do
      message :hide, "Hide", doc: "The toggle's name while the content shows."
      message :show, "Show", doc: "The toggle's name while the content is hidden."
      message :page, "Page {$page :integer}", doc: "The page."

      message :items,
              ".match {$count :integer}\n0 {{No items}}\none {{{$count} item}}\n* {{{$count} items}}",
              doc: "The count."
    end

    template ~PYRO"""
    <div>
      <button
        type="button"
        :part="toggle"
        aria-label={if own_open, do: msg(:hide), else: msg(:show)}
        aria-current={if own_open, do: "page", else: "false"}
        :on-click={toggle()}
      >Toggle</button>
      <div
        :part="content"
        title={if own_open, do: msg(:items, count: count), else: msg(:page, page: page)}
        hidden={not own_open}
      >
        Content
      </div>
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
