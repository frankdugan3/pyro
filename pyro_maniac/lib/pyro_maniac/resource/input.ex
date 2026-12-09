defmodule PyroManiac.Resource.Input do
  @moduledoc """
  The input of a field in every form that pyro_maniac generates for the
  resource (the form of `:pm-run` without a fragment), in place of the one
  that its type gives.

  ```elixir
  pyro_maniac do
    default_label :name
    input :kind, :select
    input :notes, :text_input
  end
  ```

  A template still picks its own: `<Select :pm-field={:kind}>` in a form
  fragment or a `:pm-form`. A verifier checks that the field is a public
  attribute or an argument of an action of the resource.
  """
  @moduledoc group: "PyroManiac"

  @inputs [
    :text_input,
    :textarea,
    :select,
    :radio_group,
    :combobox,
    :checkbox,
    :switch,
    :date_input,
    :date_time_input,
    :time_input
  ]

  use PyroManiac.Dsl.Entity,
    name: :input,
    describe: "The input of a field in every generated form of the resource.",
    args: [:field, :input],
    schema: [
      field: [
        doc: "The attribute or the argument.",
        required: true,
        type: :atom
      ],
      input: [
        doc: "The input: #{Enum.map_join(@inputs, ", ", &"`#{inspect(&1)}`")}.",
        required: true,
        type: {:one_of, @inputs}
      ]
    ]

  @doc "The inputs that `input` takes."
  def inputs, do: @inputs

  @doc """
  The component of the runtime's provider that renders an input
  (`"RadioGroup"`).

      iex> PyroManiac.Resource.Input.component(:radio_group)
      "RadioGroup"

      iex> PyroManiac.Resource.Input.component(:date_time_input)
      "DateTimeInput"
  """
  def component(input), do: Macro.camelize(Atom.to_string(input))
end
