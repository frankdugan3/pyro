defmodule Pyro.Exemplars.Ranges do
  @moduledoc false
  # `:for` over a range: empty when the end is before the start, a nested
  # range whose bounds read the outer variable, a range from 1, and
  # integer arithmetic on the variable. `mark` is a part that both the rows
  # and the cells share.
  use Pyro.Component, design: "../design.json"

  component :ex_ranges do
    description "Ranges."
    guide "An exemplar of `:for` over a range."

    prop :count, :integer, default: 3, doc: "The rows."

    template ~PYRO"""
    <div>
      <span :for={i <- 0..(count - 1)} :part="mark row" data-row={i}>
        <span :for={j <- 1..(i + 1)} :part="mark cell" data-col={rem(j, 3)}>{j}</span>
      </span>
    </div>
    """

    style ~CSS"""
    [part~="mark"] {
      display: inline-block;
    }

    :host > [data-row="0"] {
      font-weight: bold;
    }
    """

    stories do
      story :default do
        part :row
        text :cell, "1"
      end

      story :empty do
        props count: 0
        no_part :row
      end
    end
  end
end
