defmodule Pyro.Exemplars.FormField do
  @moduledoc false
  # `form_field`: LiveView's `field={@form[:email]}` fills the id, `name`,
  # `value` and `errors` (the changeset's, once the field is used), as
  # `core_components`' `input/1` does. Solid takes the props.
  use Pyro.Component, design: "../design.json"

  component :ex_form_field do
    composite? true
    description "An input of a form."
    guide "An exemplar of `form_field`."

    prop :label, :string, required?: true, doc: "The label."
    prop :name, :string, doc: "The name in the form."
    prop :value, :string, doc: "The value."
    prop :errors, {:list, :string}, default: [], doc: "The errors to show."

    form_field name: :name, value: :value, errors: :errors

    template ~PYRO"""
    <div>
      <label :part="label" for={id_of(:control)}>{label}</label>
      <input
        :part="control"
        id={id_of(:control)}
        name={name}
        value={value}
        aria-invalid={not Enum.empty?(errors) and "true"}
      />
      <p :for={error <- errors} :part="error">{error}</p>
    </div>
    """

    stories do
      story :default do
        props label: "Email", name: "user[email]", value: "ada@example.com"
        part :control
        no_part :error
      end

      story :errors do
        props label: "Email", name: "user[email]", value: "ada", errors: ["is invalid"]
        text :error, "is invalid"
      end
    end
  end
end
