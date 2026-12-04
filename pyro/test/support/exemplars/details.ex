defmodule Pyro.Exemplars.Details do
  @moduledoc false
  # An event with a detail: `emit(:page, page: n)` pushes the detail as the
  # value in LiveView (`JS.push(@on_page, value: %{page: n})`) and passes
  # it to the callback in Solid (`p.onPage?.({ page: n })`).
  use Pyro.Component, design: "../design.json"

  component :ex_details do
    description "Event details."
    guide "An exemplar of an event with a detail."

    prop :count, :integer, default: 3, doc: "The pages."
    event :page, detail: [page: :integer], doc: "The user chose a page."

    template ~PYRO"""
    <div>
      <button :for={n <- 1..count} type="button" :part="page" :on-click={emit(:page, page: n)}>
        {n}
      </button>
    </div>
    """

    stories do
      story :default do
        handles [:page]
        text :page, "1"
      end
    end
  end
end
