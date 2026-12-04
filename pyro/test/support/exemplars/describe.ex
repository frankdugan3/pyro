defmodule Pyro.Exemplars.Describe do
  @moduledoc false
  # `describe`: a part described by another while it renders. The name is
  # described by its error (`:if`), each row's input by its own error
  # (`key:`, `hidden={...}`), and `invalid: true` adds `aria-invalid`.
  use Pyro.Component, design: "../design.json"

  @row {:map, [id: :string, error: {:optional, :string}]}

  component :ex_describe do
    composite? true
    description "Inputs described by their errors."
    guide "An exemplar of `describe`."

    prop :error, :string, doc: "The error of the name."
    prop :rows, {:list, @row}, default: [], doc: "The rows."

    describe :name_input, by: :name_error, invalid: true
    describe :row_input, by: :row_error, key: row.id

    template ~PYRO"""
    <div>
      <input :part="name_input" type="text" />
      <p :if={error != nil} :part="name_error">{error}</p>
      <div :for={row <- rows} :key={row.id} :part="row">
        <input :part="row_input" type="text" />
        <p :part="row_error" hidden={row.error == nil}>{row.error || ""}</p>
      </div>
    </div>
    """

    stories do
      story :default do
        props error: "Enter a name.", rows: [%{id: "a", error: "Too long."}, %{id: "b"}]
        part :name_error
      end
    end

    conformance do
      expect "a name without an error is not described" do
        given rows: []
        no_part :name_error
      end
    end
  end
end
