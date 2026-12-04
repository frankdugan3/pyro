defmodule Pyro.Exemplars.Link do
  @moduledoc false
  # `live_view: :link`: LiveView renders `<.link>`.
  use Pyro.Component, design: "../design.json"

  component :ex_link do
    description "A link."
    guide "An exemplar of a link root."

    prop :href, :string, required?: true, live_view: :link, doc: "The target."
    slot :inner_block, required?: true, doc: "The text."

    template ~PYRO"""
    <a href={href}><:slot /></a>
    """

    stories do
      story :default do
        props href: "#x"
        slots inner_block: "Go"
        root tag: :a, attrs: [href: "#x"]
      end
    end
  end
end
