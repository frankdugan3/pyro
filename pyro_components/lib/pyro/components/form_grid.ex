defmodule Pyro.Components.FormGrid do
  @moduledoc "A grid of values and inputs, whose tracks come from the content role of each."
  use Pyro.Component, design: "design.json"

  component :form_grid do
    description "A grid of values and inputs, whose tracks come from the content role of each."

    guide """
    Put values (and, later, inputs) in the default slot, each with its
    `width`: code, term, name, phrase or prose. Each child takes the track
    of its width from the design and grows a little to fill the line, so a
    line of a code, a name and a phrase keeps their proportions. Set
    `columns` (1 to 4) to cap the children on a line. On a phone each child
    is a full row. An app's own child sets `data-width` itself. The gaps
    are the design's, so the density mode makes them smaller.
    """

    prop :columns, :integer,
      reflect?: true,
      doc: "The most children on one line, from 1 to 4. Without it, as many as fit."

    prop :label, :string,
      text?: true,
      doc: "The accessible name of the grid. With it, the grid is a group."

    slot :inner_block, doc: "The values and inputs of the grid."

    template ~PYRO"""
    <div role={label != nil and "group"} aria-label={label}><:slot /></div>
    """

    style ~CSS"""
    :host {
      --_gap-x: --space(6);
      --_gap-y: --space(6);
      display: flex;
      flex-wrap: wrap;
      gap: var(--_gap-y) var(--_gap-x);
      align-items: flex-start;
      inline-size: 100%;
      min-inline-size: 0;
    }

    /* Each child grows from the track of its width. */
    :host > * {
      flex: 1 1 --width(name);
      min-inline-size: 0;
    }

    :host > [data-width="code"] {
      flex-basis: --width(code);
    }

    :host > [data-width="term"] {
      flex-basis: --width(term);
    }

    :host > [data-width="phrase"] {
      flex-basis: --width(phrase);
    }

    :host > [data-width="prose"] {
      flex-basis: 100%;
      max-inline-size: --width(prose);
    }

    /* `columns` caps the children on a line. */
    :host([data-columns="1"]) > * {
      flex-basis: 100%;
    }

    :host([data-columns="2"]) > * {
      max-inline-size: calc((100% - var(--_gap-x)) / 2);
    }

    :host([data-columns="3"]) > * {
      max-inline-size: calc((100% - 2 * var(--_gap-x)) / 3);
    }

    :host([data-columns="4"]) > * {
      max-inline-size: calc((100% - 3 * var(--_gap-x)) / 4);
    }

    @media (max-width: 40rem) {
      :host {
        --_gap-y: --space(4);
      }

      :host > * {
        flex-basis: 100%;
        max-inline-size: none;
      }
    }
    """

    stories do
      story :default do
        slots inner_block: [
                {Pyro.Components.Value, [label: "Batch", width: :code],
                 [inner_block: "B-2026-043"]},
                {Pyro.Components.Value, [label: "Brewer", width: :name],
                 [inner_block: "Ada Lovelace"]},
                {Pyro.Components.Value, [label: "Address", width: :phrase],
                 [inner_block: "Hop Lane 3, Munich"]}
              ]

        root tag: :div
        no_attr :role
      end

      story :two_columns do
        props columns: 2, label: "Batch"

        slots inner_block: [
                {Pyro.Components.Value, [label: "Batch", width: :name],
                 [inner_block: "B-2026-043"]},
                {Pyro.Components.Value, [label: "Brewer", width: :name],
                 [inner_block: "Ada Lovelace"]},
                {Pyro.Components.Value, [label: "Style", width: :name], [inner_block: "Pale ale"]}
              ]

        root attrs: [role: "group", aria_label: "Batch", data_columns: "2"]
      end
    end
  end
end
