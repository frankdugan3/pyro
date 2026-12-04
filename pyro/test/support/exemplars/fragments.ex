defmodule Pyro.Exemplars.Fragments do
  @moduledoc false
  # A fragment: LiveView gets a private function component with one `attr`
  # per value it reads (a prop, an optional prop, a slot, an event, the
  # id), Solid a local function over the props.
  use Pyro.Component, design: "../design.json"

  component :ex_fragments do
    description "Fragments."
    guide "An exemplar of fragments."

    prop :title, :string, required?: true, doc: "The title."
    prop :note, :string, doc: "A note after the title."
    slot :actions, doc: "Actions."
    event :close, doc: "The user closed it."

    fragment :heading, ~PYRO"""
    <h2 :part="title" id={id_of(:title)}>
      {title}<span :if={note != nil} :part="note">{note}</span>
    </h2>
    <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
    <button :if={handled?(:close)} :part="close" type="button" :on-click={emit(:close)}>x</button>
    """

    template ~PYRO"""
    <section aria-labelledby={id_of(:title)}>
      <.heading />
    </section>
    """

    stories do
      story :default do
        props title: "Batches"
        text :title, "Batches"
        no_part :note
        no_part :close
      end

      story :full do
        props title: "Batches", note: "12"
        slots actions: "New"
        handles [:close]
        text :note, "12"
        text :actions, "New"
        part :close
      end
    end
  end
end
