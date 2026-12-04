defmodule Pyro.Exemplars.Active do
  @moduledoc false
  # `active_descendant`: the focus stays in a search input whose
  # `aria-activedescendant` names the active option of the results (Down
  # and Up wrap, Page Down and Page Up move by 8, the text filters the
  # options, Enter or a click sends `run`), and a list that keeps the focus
  # itself, with typeahead and the selected option active at first.
  use Pyro.Component, design: "../design.json"

  component :ex_active do
    composite? true
    description "Active options by aria-activedescendant."
    guide "An exemplar of `active_descendant`."

    prop :items, {:list, :string}, default: [], doc: "The results."
    prop :selected, :string, doc: "The selected option of the list."

    event :run, detail: [id: :string], doc: "The user ran a result."

    active_descendant :results do
      control :search
      options :result
      wrap true
      page 8
      filter :search
      choose :run
      selection_follows true
    end

    active_descendant :list do
      reset :selected
      typeahead true
    end

    template ~PYRO"""
    <div>
      <input
        :part="search"
        type="text"
        role="combobox"
        aria-label="Search"
        aria-expanded="true"
        aria-controls={id_of(:results)}
      />
      <ul :part="results" id={id_of(:results)} role="listbox" aria-label="Results">
        <li :for={i <- items} :key={i} :part="result" role="option" data-value={i}>{i}</li>
      </ul>
      <ul :part="list" role="listbox" aria-label="Choices" tabindex="0">
        <li :for={i <- items} :key={i} role="option" data-value={i} aria-selected={i == selected}>
          {i}
        </li>
      </ul>
    </div>
    """

    stories do
      story :default do
        props items: ["Batches", "Tanks"], selected: "Tanks"
        handles [:run]
        part :result
      end
    end
  end
end
