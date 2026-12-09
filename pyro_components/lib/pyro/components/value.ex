defmodule Pyro.Components.Value do
  @moduledoc "A value in view mode, with its label and its help text."
  use Pyro.Component, design: "design.json"

  component :value do
    propagate [:color, :font_size, :white_space]
    description "A value in view mode, with its label and its help text."

    guide """
    Use a value to show a field of a record that the user does not edit. Put
    the value in the default slot and its help text in the `description`
    slot. The label sits where the label of an input sits, so a form in view
    mode and in edit mode line up; an input in view mode (`view`) renders
    a value with its text in `value`. With `hide_label`, the label is for
    assistive technology only, as in a part of a compound value. When
    there is no value, leave the default slot out: the value shows a dash,
    and assistive technology reads "None". Set `masked` for a sensitive value: it shows
    dots instead of the content (which may be left out until it is
    revealed), and when the parent handles `reveal`, a Show button sends
    it; then clear `masked`. Set `width` to the content
    role, which a form grid lays out by.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the value."

    prop :value, :string,
      doc:
        "The value as text, when the default slot is empty, as an input in view mode gives it. Nil or empty shows as empty."

    prop :width, {:enum, [:code, :term, :name, :phrase, :prose]},
      reflect?: true,
      doc:
        "The content role of the value, which a form grid lays out by. A code uses tabular digits; prose keeps its line breaks."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :masked, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the value is hidden behind dots, such as a sensitive value."

    slot :inner_block, doc: "The value. Without it, the value shows as empty."
    slot :description, doc: "The help text of the value."

    event :reveal, doc: "The user pressed Show on a masked value. Clear `masked` to show it."

    messages do
      message :empty, "None", doc: "The text that assistive technology reads for an empty value."

      message :hidden, "Hidden value",
        doc: "The text that assistive technology reads for a masked value."

      message :show, "Show", doc: "The text of the button that reveals a masked value."
    end

    template ~PYRO"""
    <dl data-empty={not masked and not slotted?(:inner_block) and (value == nil or value == "") and ""}>
      <dt :part="label" :sr-only={hide_label}>{label}</dt>
      <dd :part="content">
        <span
          :if={not masked and not slotted?(:inner_block) and (value == nil or value == "")}
          :part="empty"
        >
          <span aria-hidden="true">—</span>
          <span :sr-only>{msg(:empty)}</span>
        </span>
        <span :if={masked} :part="mask">
          <span :part="dots" aria-hidden="true">••••••••</span>
          <span :sr-only>{msg(:hidden)}</span>
        </span>
        <Pyro.Components.Button
          :if={masked and handled?(:reveal)}
          :part="reveal"
          variant={:ghost}
          size={:sm}
          label={msg(:show)}
          :on-click={emit(:reveal)}
        />
        <span :if={slotted?(:inner_block) and not masked} :part="value"><:slot /></span>
        <span
          :if={not slotted?(:inner_block) and not masked and value != nil and value != ""}
          :part="text"
        >{value}</span>
      </dd>
      <dd :if={slotted?(:description)} :part="description"><:slot name="description" /></dd>
    </dl>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      inline-size: 100%;
      min-inline-size: 0;
      margin: 0;
    }

    [part~="label"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
      line-height: 1.25;
    }

    /* A row, so the space between the mask and Show is the margin. */
    [part~="content"] {
      position: relative;
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      min-block-size: 1.5em;
      margin: 0;
      overflow-wrap: anywhere;
    }

    :host([data-width="code"]) [part~="content"] {
      font-variant-numeric: tabular-nums;
    }

    :host([data-width="prose"]) [part~="content"] {
      max-inline-size: --width(prose);
      white-space: pre-line;
    }

    [part~="empty"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="mask"] {
      margin-inline-end: --space(2);
      color: --color(neutral, contrast_muted);
    }

    [part~="dots"] {
      letter-spacing: 0.1em;
    }

    [part~="description"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }
    """

    stories do
      story :default do
        props label: "Batch"
        slots inner_block: "B-2026-043"
        root tag: :dl
        text :label, "Batch"
        text :value, "B-2026-043"
        no_part :empty
        no_part :description
      end

      story :empty do
        props label: "Notes"
        root attrs: [data_empty: true]
        part :empty
        no_part :value
      end

      story :text do
        props label: "Batch", value: "B-2026-043"
        text :text, "B-2026-043"
        no_part :empty
      end

      story :masked do
        props label: "API key", masked: true
        handles [:reveal]
        slots inner_block: "sk-123"
        part :mask
        part :reveal
        no_part :value
      end

      story :with_description do
        props label: "Original gravity", width: :code
        slots inner_block: "1.052", description: "Measured at 20 °C."
        root attrs: [data_width: "code"]
        text :description, "Measured at 20 °C."
      end

      story :masked_german do
        locale "de"
        props label: "API-Schlüssel", masked: true
        handles [:reveal]
        text :reveal, "Anzeigen"
      end
    end

    conformance do
      expect "a masked value without a handler has no Show button" do
        given label: "API key", masked: true
        part :mask
        no_part :reveal
      end

      expect "a hidden label is for assistive technology only" do
        given label: "Batch", hide_label: true
        part :label
      end
    end
  end
end
