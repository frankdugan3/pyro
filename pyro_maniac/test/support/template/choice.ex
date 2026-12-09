defmodule PyroManiac.Fixtures.Choice do
  @moduledoc false
  # A searchable choice of a form (Combobox): one or several values, and free
  # text; `:pm-field` fills it.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_choice do
    description "A choice."
    guide("A component with `selected` and `search`, for the tests of `:pm-field` on a list.")

    prop(:label, :string, text?: true, required?: true, doc: "The label.")
    prop(:name, :string, doc: "The name.")

    prop(:selected, {:list, {:map, [value: :string, label: :string]}},
      default: [],
      doc: "The chosen."
    )

    prop(:options, {:list, {:map, [value: :string, label: :string]}},
      default: [],
      doc: "The options."
    )

    prop(:multiple, :boolean, default: false, doc: "Several values.")
    prop(:free_text, :boolean, default: false, doc: "The typed text is a value.")
    prop(:loading, :boolean, default: false, doc: "A search runs.")
    prop(:errors, {:list, :string}, default: [], doc: "The errors.")
    event(:search, detail: [text: :string], doc: "The user typed.")

    event(:change,
      detail: [value: {:list, {:map, [value: :string, label: :string]}}],
      doc: "The choice."
    )

    form_field(name: :name, errors: :errors)

    template(~PYRO"""
    <div><label for={id_of(:control)}>{label}</label><input :part="control" id={id_of(:control)} name={name} /></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.ChoiceLibrary do
  @moduledoc false
  use Pyro.Library,
    design: "./design.json",
    components: [PyroManiac.Fixtures.Choice]

  description "The searchable choice of the tests of list fields."
  guide "A test library."
  npm_scope "@fixtures"
end

defmodule PyroManiac.Fixtures.ChoiceUI do
  @moduledoc false
  # The fixture app with the searchable choice.
  def __pyro_app__,
    do: %{
      Pyro.App.config(PyroManiac.Fixtures.UI)
      | libraries:
          Pyro.App.config(PyroManiac.Fixtures.UI).libraries ++ [PyroManiac.Fixtures.ChoiceLibrary]
    }
end
