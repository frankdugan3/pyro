defmodule Pyro.Exemplars.Positions do
  @moduledoc false
  # Places from CSS, not JavaScript: a part's `style` sets private custom
  # properties from the data (`--_offset`, `--_span`), and the component's
  # `~CSS` computes the place from them, so neither target runs a script.
  use Pyro.Component, design: "../design.json"

  component :ex_positions do
    description "Places from CSS."
    guide "An exemplar of a part's `style` with custom properties."

    prop :bars, {:list, {:map, [id: :string, offset: :integer, span: :integer]}},
      default: [%{id: "a", offset: 0, span: 2}, %{id: "b", offset: 3, span: 1}],
      doc: "The bars, in days."

    template ~PYRO"""
    <div>
      <span
        :for={bar <- bars}
        :key={bar.id}
        :part="bar"
        style={"--_offset: " <>
          Integer.to_string(bar.offset) <>
          "; --_span: " <>
          Integer.to_string(bar.span)}
      >
        {bar.id}
      </span>
    </div>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: block;
    }

    [part~="bar"] {
      --_offset: 0;
      --_span: 1;
      position: absolute;
      inset-inline-start: calc(var(--_offset) * 1rem);
      inline-size: calc(var(--_span) * 1rem);
    }
    """

    stories do
      story :default do
        text :bar, "a"
      end
    end
  end
end
