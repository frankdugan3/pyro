defmodule Pyro.Components.FormItem do
  @moduledoc "An item of a FormGrid with the width of its size."
  use Pyro.Component, design: "design.json"

  component :form_item do
    description "An item of a FormGrid with the width of its size."

    guide """
    Wrap an input or a value of a FormGrid in it to give it the width of a
    form track of the design: `code` (a short code), `term`, `name`,
    `phrase` or `prose` (a whole line).
    """

    prop :size, {:enum, [:code, :term, :name, :phrase, :prose]},
      default: :name,
      reflect?: true,
      doc: "The track of the design that the item takes."

    slot :inner_block, required?: true, doc: "The input or the value."

    template ~PYRO"""
    <div><:slot /></div>
    """

    style ~CSS"""
    :host {
      min-inline-size: 0;
      max-inline-size: --size(track_name);
    }

    :host([data-size="code"]) {
      max-inline-size: --size(track_code);
    }

    :host([data-size="term"]) {
      max-inline-size: --size(track_term);
    }

    :host([data-size="phrase"]) {
      max-inline-size: --size(track_phrase);
    }

    :host([data-size="prose"]) {
      max-inline-size: --width(prose);
    }
    """

    stories do
      story :default do
        props size: :term
        slots inner_block: "A field"
        root attrs: [data_size: "term"]
      end
    end
  end
end
