defmodule Pyro.Exemplars.Ids do
  @moduledoc false
  # `id_of/1`: the id of a part, from the root's `id` (required in
  # LiveView, `createUniqueId()` when not given in Solid).
  use Pyro.Component, design: "../design.json"

  component :ex_ids do
    description "Part ids."
    guide "An exemplar of `id_of/1`."

    prop :open, :boolean, default: true, doc: "When true, the content shows."

    template ~PYRO"""
    <div>
      <button type="button" :part="toggle" aria-controls={id_of(:content)} aria-expanded={open}>Toggle</button>
      <div :part="content" id={id_of(:content)} hidden={not open}>Content</div>
    </div>
    """

    stories do
      story :default do
        part :toggle
        text :content, "Content"
      end

      story :closed do
        props open: false
        part :content
      end
    end
  end
end
