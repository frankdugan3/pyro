defmodule Pyro.Exemplars.Branches do
  @moduledoc false
  # `:if` and `:else`, at the root and inside it.
  use Pyro.Component, design: "../design.json"

  component :ex_branches do
    description "The branches."
    guide "An exemplar of `:if` and `:else`."

    prop :href, :string, doc: "A link target. With it, the root is a link."
    prop :open, :boolean, default: false, doc: "Which inner branch renders."

    template ~PYRO"""
    <a :if={href != nil} href={href}>
      <span :if={open} :part="state">open</span>
      <span :else :part="state">closed</span>
    </a>
    <span :else>
      <span :if={open} :part="state">open</span>
    </span>
    """

    stories do
      story :link do
        props href: "#a", open: true
        root tag: :a, attrs: [href: "#a"]
        text :state, "open"
      end

      story :closed_link do
        props href: "#a"
        text :state, "closed"
      end

      story :plain do
        root tag: :span
        no_part :state
        no_attr :href
      end
    end
  end
end
