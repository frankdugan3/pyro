defmodule Pyro.Components.Row do
  @moduledoc "Children on one line when there is room. They wrap as a unit."
  use Pyro.Component, design: "design.json"

  component :row do
    description "Children on one line when there is room. They wrap as a unit."

    guide """
    Use a row for a few controls or values that belong together, such as two
    inputs of a compound or a field and its button. The children keep their
    own size, and the row wraps when there is no room. `align` sets the
    cross axis; the default, end, lines up controls with labels above them.
    The gap is the design's, so the density mode scales it: a row takes no
    gap, margin or padding.
    """

    prop :align, {:enum, [:start, :center, :end, :baseline]},
      default: :end,
      reflect?: true,
      doc: "The alignment of the children on the cross axis."

    prop :justify, {:enum, [:start, :end, :between]},
      default: :start,
      reflect?: true,
      doc: "The distribution of the children on the line."

    slot :inner_block, doc: "The children of the row."

    template ~PYRO"""
    <div><:slot /></div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-wrap: wrap;
      gap: --space(3);
      align-items: flex-end;
      min-inline-size: 0;
    }

    :host([data-align="start"]) {
      align-items: flex-start;
    }

    :host([data-align="center"]) {
      align-items: center;
    }

    :host([data-align="baseline"]) {
      align-items: baseline;
    }

    :host([data-justify="end"]) {
      justify-content: flex-end;
    }

    :host([data-justify="between"]) {
      justify-content: space-between;
    }
    """

    stories do
      story :default do
        slots inner_block: [
                {Pyro.Components.Button, label: "One", variant: :outline},
                {Pyro.Components.Button, label: "Two", variant: :outline},
                {Pyro.Components.Button, label: "Three", variant: :outline}
              ]

        root tag: :div, attrs: [data_align: "end", data_justify: "start"]
      end

      story :between do
        props justify: :between, align: :center

        slots inner_block: [
                {Pyro.Components.Button, label: "Start", variant: :ghost},
                {Pyro.Components.Button, label: "End", variant: :solid}
              ]

        root attrs: [data_align: "center", data_justify: "between"]
      end
    end
  end
end
