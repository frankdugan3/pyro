defmodule Pyro.Exemplars.Expressions do
  @moduledoc false
  # Each Expr form: and/or/not, cond and value, == nil, ||, enum
  # comparison, <>, if, a list function with a capture, and replace_all.
  # An `if` as an argument before others is a call, `if(c, do: x, else: y)`.
  use Pyro.Component, design: "../design.json"

  component :ex_expressions do
    description "The expression forms."
    guide "An exemplar of the expression lowering."

    prop :first, :string, doc: "An optional name."
    prop :last, :string, required?: true, doc: "A required name."
    prop :count, :integer, default: 0, doc: "A number."
    prop :mode, {:enum, [:a, :b]}, default: :a, doc: "An enum."

    prop :items, {:list, {:map, [label: :string, done: :boolean]}},
      default: [],
      doc: "A list of maps."

    prop :quiet, :boolean, default: false, doc: "A boolean."

    template ~PYRO"""
    <p>
      <span :part="full">{last <> "!"}</span>
      <span :part="fallback">{first || last}</span>
      <span :part="flag" title={first != nil and "named"}></span>
      <span :if={count > 1 and mode == :b} :part="many">{count}</span>
      <span :if={not quiet or first == nil} :part="loud">loud</span>
      <span :part="done">{Enum.count(Enum.filter(items, & &1.done))}</span>
      <span :part="choice">{if mode == :a, do: "first", else: "second"}</span>
      <span :part="replaced">{replace_all(last, "o", "0")}</span>
      <span :part="nested">{if if(first == nil, do: quiet, else: true),
        do: "named or quiet",
        else: "plain"}</span>
      <span :part="picked">{Enum.count(Enum.filter(if(mode == :b, do: items, else: []), & &1.done))}</span>
    </p>
    """

    stories do
      story :default do
        props last: "Doe"
        text :full, "Doe!"
        text :fallback, "Doe"
        no_part :many
        part :loud
        text :done, "0"
        text :choice, "first"
        text :replaced, "D0e"
        text :nested, "plain"
        text :picked, "0"
      end

      story :full do
        props first: "Jane",
              last: "Doe",
              count: 3,
              mode: :b,
              quiet: true,
              items: [
                %{label: "a", done: true},
                %{label: "b", done: false},
                %{label: "c", done: true}
              ]

        text :fallback, "Jane"
        text :many, "3"
        no_part :loud
        text :done, "2"
        text :choice, "second"
        text :nested, "named or quiet"
        text :picked, "2"
      end
    end
  end
end
