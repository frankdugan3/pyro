defmodule Pyro.Components.Textarea do
  @moduledoc "A multi-line text input that grows with its text."
  use Pyro.Component, design: "design.json"

  component :textarea do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A multi-line text input that grows with its text."

    guide """
    Set `label`, and `rows` for the least height (3 lines by default). The
    input grows with its text, up to half the height of the window, then
    scrolls. In a LiveView form, pass `field={@form[:notes]}`. Outside a
    form, and in Solid, it sends `input` with the text; with `value` the
    text is the caller's.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."
    prop :name, :string, doc: "The name of the input in the form."
    prop :value, :string, doc: "The text. Without it, the text is the user's."
    prop :rows, :integer, doc: "The least height, in lines. Without it, 3 lines."

    prop :placeholder, :string,
      text?: true,
      doc: "A hint in the empty input. It does not replace the label."

    prop :max_length, :integer, doc: "The most characters."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the input."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a value. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the input takes no input."
    prop :read_only, :boolean, default: false, doc: "When true, the text shows but cannot change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :autofocus, :boolean,
      default: false,
      doc: "When true, the input takes the focus when it shows."

    prop :width, {:enum, [:code, :term, :name, :phrase, :prose]},
      reflect?: true,
      doc:
        "The width, from the content role of the value. Without it, the input is as wide as its container."

    slot :description, doc: "Help text under the label."

    event :input, detail: [value: :string], doc: "The user changed the text."

    form_field name: :name, value: :value, errors: :errors
    field :control, frame: Pyro.Components.Field, view: Pyro.Components.Value

    template ~PYRO"""
    <div style={"--_textarea-rows: " <> Integer.to_string(rows || 3)}>
      <textarea
        :part="control"
        :concept={field(:standard)}
        name={name}
        value={value}
        rows={rows}
        placeholder={placeholder}
        maxlength={max_length}
        required={required}
        disabled={disabled}
        readonly={read_only}
        autofocus={autofocus}
        :on-input={emit(:input, value: target_value())}
      ></textarea>
    </div>
    """

    style ~CSS"""
    /* `--_textarea-rows` comes from `rows`, in the root's style. */
    :host {
      --_textarea-rows: 3;
      display: block;
      inline-size: 100%;
      min-inline-size: 0;
    }

    :host([data-width="code"]) {
      max-inline-size: --width(code);
    }

    :host([data-width="term"]) {
      max-inline-size: --width(term);
    }

    :host([data-width="name"]) {
      max-inline-size: --width(name);
    }

    :host([data-width="phrase"]) {
      max-inline-size: --width(phrase);
    }

    /* The field concept draws the box; the text sets its height. */
    [part~="control"] {
      --_field-block-size: calc(var(--_textarea-rows) * 1lh + 2 * --space(2));
      display: block;
      box-sizing: border-box;
      inline-size: 100%;
      max-block-size: 50vh;
      margin: 0;
      padding-block: --space(2);
      field-sizing: content;
      font-family: inherit;
      line-height: 1.5;
      resize: vertical;

      &:disabled {
        cursor: not-allowed;
      }

      &::placeholder {
        color: --color(neutral, contrast_muted);
      }
    }
    """

    stories do
      story :default do
        props label: "Tasting notes", name: "notes", value: "Citrus, pine, a dry finish."
        part :control
        # Without `rows`: 3 lines, and no `rows` attribute on the control.
        root attrs: [style: "--_textarea-rows: 3"]
      end

      story :empty do
        props label: "Tasting notes", name: "notes", placeholder: "What do you taste?", rows: 5
        handles [:input]
        slots description: "Aroma, flavor and finish."
        root attrs: [style: "--_textarea-rows: 5"]
      end

      story :errors do
        props label: "Tasting notes",
              name: "notes",
              value: "",
              required: true,
              errors: ["can't be blank"]

        part :control
      end
    end

    conformance do
      behavior "typing sends input with the text" do
        story :empty
        focus part: :control
        press "a"
        emitted :input, value: "a"
      end
    end
  end
end
