defmodule Pyro.Exemplars.WithNarrowing do
  @moduledoc false
  # An enum narrowed by `==`, `!=`, `in` and `not in` where a narrower enum
  # is expected (TypeScript asserts the narrowed type); decimals, formatted
  # and compared by value (a `Decimal` or its string in LiveView, a string
  # in Solid); a helper that reads an optional field of a map (`r[:start]`
  # in LiveView); a root style whose own part may be missing.
  use Pyro.Component, design: "../design.json"

  @range {:map, [start: {:optional, :integer}, stop: :integer]}

  component :ex_with_narrowing do
    description "Narrowed enums, decimals and optional fields."
    guide "An exemplar of enum narrowing, `:decimal` and optional fields in helpers."

    prop :tone, {:enum, [:neutral, :info, :danger]}, default: :neutral, doc: "A tone."
    prop :level, {:enum, [:sm, :md, :lg]}, default: :lg, doc: "A level."
    prop :mark, {:enum, [:sm, :md, :lg]}, doc: "An optional level."
    prop :amount, :decimal, default: "1234.50", doc: "An amount."
    prop :limit, :decimal, doc: "An optional limit."
    prop :range, @range, default: %{stop: 10}, doc: "A range whose start may be missing."
    prop :hue, :integer, doc: "An optional hue."

    helper :span do
      arg :range, @range
      returns :integer
      doc "The length of the range, from 0 without a start."

      examples [{[%{stop: 10}], 10}, {[%{start: 4, stop: 10}], 6}]

      body do: if(range.start == nil, do: range.stop, else: range.stop - range.start)
    end

    helper :size_name do
      arg :size, {:enum, [:sm, :md]}
      returns :string
      doc "The name of a size."
      examples [{[:sm], "small"}, {[:md], "medium"}]

      body do: if(size == :sm, do: "small", else: "medium")
    end

    template ~PYRO"""
    <div style={if hue != nil, do: "--_ex-hue: " <> Integer.to_string(hue), else: nil}>
      <Pyro.Exemplars.Nested :part="nested" size={if level == :lg, do: :md, else: level} />
      <Pyro.Exemplars.Nested :if={level in [:sm, :md]} :part="inner" size={level} />
      <span :if={level != :lg} :part="size">{size_name(level)}</span>
      <span :if={mark != nil and mark not in [:lg]} :part="mark">{size_name(mark)}</span>
      <span :if={tone != :neutral} :part="tone">{tone}</span>
      <span :part="amount">{format(amount, :number, min_fraction: 2)}</span>
      <span :if={limit != nil and amount > limit} :part="over">over</span>
      <span :if={amount == 0} :part="zero">zero</span>
      <span :part="span">{Integer.to_string(span(range))}</span>
    </div>
    """

    stories do
      story :default do
        part :nested
        no_part :inner
        no_part :size
        no_part :mark
        no_part :tone
        text :amount, "1,234.50"
        no_part :over
        no_part :zero
        text :span, "10"
      end

      story :narrowed do
        props tone: :danger,
              level: :sm,
              mark: :md,
              amount: "20",
              limit: "19.5",
              range: %{start: 4, stop: 10},
              hue: 30

        root attrs: [style: "--_ex-hue: 30"]
        part :inner
        text :size, "small"
        text :mark, "medium"
        text :tone, "danger"
        text :amount, "20.00"
        text :over, "over"
        text :span, "6"
      end

      story :zero do
        locale "de"
        props amount: "0.00", limit: "0", mark: :lg
        no_part :mark
        text :amount, "0,00"
        no_part :over
        text :zero, "zero"
      end
    end
  end
end
