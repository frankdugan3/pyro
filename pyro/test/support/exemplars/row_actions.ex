defmodule Pyro.Exemplars.RowActions do
  @moduledoc false
  # Actions that take values, on rows of a loop: Manage opens one row's
  # panel (`manage(item.id)`, an attribute per row that reads the state and
  # the loop variable, which LiveView's hook gets from `data-state-args`),
  # Rename pre-fills its input (`set_value` with a key) and selects it,
  # Enter renames (`value_of` with a key), Delete moves the focus to the
  # first of a list, and Add makes the new row's id in the browser (`uid()`
  # as a value of the call) and focuses it once the caller renders it.
  # Escape steps back while a row is open and lets the key go on otherwise
  # (`:keys` with a `when`). The search filters the items (`set_value`
  # clears it), "No match" shows while nothing does (`empty`), and Enter
  # chooses the active item by an action. `problem` goes back to its
  # default when `items` changes (`reset_on`).
  use Pyro.Component, design: "../design.json"

  @item {:map, [id: :string, name: :string, shared: :boolean]}

  component :ex_row_actions do
    composite? true
    description "Rows with their own actions."
    guide "An exemplar of actions that take values."

    prop :items, {:list, @item}, default: [], doc: "The items."

    event :rename, detail: [id: :string, name: :string], doc: "The user renamed an item."
    event :delete, detail: [id: :string], doc: "The user deleted an item."
    event :add, detail: [id: :string], doc: "The user added an item."
    event :pick, detail: [id: :string], doc: "The user chose an item in the search."

    state :managed, :string, default: "", doc: "The id of the row whose panel shows."
    state :renaming, :boolean, default: false, doc: "Whether the open row shows its rename form."

    state :problem, :boolean,
      default: false,
      reset_on: [:items],
      doc: "Whether the new name is empty."

    action :manage do
      arg :key, :string
      set :renaming, false
      set :managed, if(managed == key, do: "", else: key)
      focus(:rename, key, when: managed != "")
      focus(:manage, key, when: managed == "")
    end

    action :start_rename do
      arg :key, :string
      arg :name, :string
      set :renaming, true
      set_value(:rename_input, name, key: key)
      select :rename_input, key
    end

    action :rename do
      arg :key, :string
      set :problem, String.trim(value_of(:rename_input, key)) == ""
      focus :rename_input, key
      guard not problem
      emit :rename, id: key, name: String.trim(value_of(:rename_input, key))
      set :managed, ""
      focus :manage, key
    end

    action :back do
      set :renaming, false
      set :managed, ""
      focus [:add, :manage]
    end

    action :remove do
      arg :key, :string
      emit :delete, id: key
      set :managed, ""
      focus [:search, :manage]
    end

    action :add_item do
      arg :key, :string
      emit :add, id: key
      focus :manage, key
    end

    action :clear do
      set_value(:search, "")
      set_checked(:all, false)
      focus :search
    end

    action :choose do
      arg :key, :string
      emit :pick, id: key
      focus :results_box, first: true
    end

    active_descendant :results do
      control :search
      filter :search
      empty(:no_match)
      choose :choose
    end

    template ~PYRO"""
    <div :keys='Escape when managed != "" -> back()  # Close the row'>
      <ul>
        <li :for={item <- items} :key={item.id} :part="row">
          <button
            :part="manage"
            type="button"
            data-key={item.id}
            aria-expanded={managed == item.id}
            :on-click={manage(item.id)}
          >
            {item.name}
          </button>
          <div :part="panel" hidden={managed != item.id}>
            <button
              :part="rename"
              type="button"
              data-key={item.id}
              hidden={renaming}
              :on-click={start_rename(item.id, item.name)}
            >Rename</button>
            <input
              :part="rename_input"
              type="text"
              data-key={item.id}
              hidden={not renaming}
              aria-invalid={problem and managed == item.id and "true"}
              :keys="Enter -> rename(item.id)"
            />
            <button :part="delete" type="button" :on-click={remove(item.id)}>Delete</button>
          </div>
        </li>
      </ul>
      <button :part="add" type="button" :on-click={add_item(uid())}>Add</button>
      <input :part="search" type="text" aria-controls="results" />
      <input :part="all" type="checkbox" aria-label="All" />
      <button :part="clear" type="button" :on-click={clear()}>Clear</button>
      <ul :part="results" role="listbox" aria-label="Results">
        <li :for={item <- items} role="option" data-value={item.id}>{item.name}</li>
      </ul>
      <p :part="no_match" hidden>No match</p>
      <Pyro.Exemplars.Leaf :part="results_box" text="Box" />
    </div>
    """

    stories do
      story :default do
        props items: [
                %{id: "a", name: "Alpha", shared: false},
                %{id: "b", name: "Beta", shared: true}
              ]

        handles [:rename, :delete, :add, :pick]
        part :manage
      end
    end
  end
end
