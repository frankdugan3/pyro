defmodule Pyro.Exemplars.Steps do
  @moduledoc false
  # The steps of an action for client-only state: an Add button opens a
  # form (`select` its input), Escape (`:keys`) and Cancel close it (`reset` it,
  # `focus` the button), and a submit sends the trimmed text, unless it is
  # empty (`guard`, `value_of`).
  use Pyro.Component, design: "../design.json"

  component :ex_steps do
    description "An Add button and its form."
    guide "An exemplar of the `focus`, `select`, `reset` and `guard` steps."

    event :add, detail: [name: :string], doc: "The user added a name."

    state :adding, :boolean, default: false, doc: "Whether the form shows."

    action :open do
      set :adding, true
      select :name_input
    end

    action :close do
      reset :form
      set :adding, false
      focus :open
    end

    action :submit do
      set :adding, false
      focus :open
      guard String.trim(value_of(:name_input)) != ""
      emit :add, name: String.trim(value_of(:name_input))
      reset :form
    end

    template ~PYRO"""
    <div>
      <button :part="open" type="button" hidden={adding} :on-click={open()}>Add</button>
      <form :part="form" hidden={not adding} :on-submit={submit()} :keys="Escape -> close()  # Cancel">
        <input :part="name_input" type="text" name="name" aria-label="Name" />
        <button type="submit">Save</button>
        <button :part="cancel" type="button" :on-click={close()}>Cancel</button>
      </form>
    </div>
    """

    stories do
      story :default do
        handles [:add]
        part :open
      end
    end
  end
end
