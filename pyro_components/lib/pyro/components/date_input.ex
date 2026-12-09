defmodule Pyro.Components.DateInput do
  @moduledoc "A native date input for a date, with an icon that opens the picker."
  use Pyro.Component, design: "design.json"

  component :date_input do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A native input for a date, with an icon that opens the picker."

    guide """
    The value, `min` and `max` are in the native form, such as
    2026-11-22; the browser shows them in its own locale. A press
    on the icon opens the browser's picker. In a LiveView form, pass
    `field={@form[:at]}`. Outside a form, and in Solid, the input sends
    `input` with the new value, and `value` is the caller's.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."
    prop :name, :string, doc: "The name of the input in the form."

    prop :value, :string,
      doc: "The value, such as 2026-11-22. Without it, the value is the user's."

    prop :min, :string, doc: "The earliest value, such as 2026-11-22."
    prop :max, :string, doc: "The latest value, such as 2026-11-22."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the input."

    prop :describedby, :string,
      doc:
        "Ids of elements that also describe the control (space separated), such as an error that the caller shows."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a value. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the input takes no input."

    prop :read_only, :boolean,
      default: false,
      doc: "When true, the value shows but cannot change."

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

    event :input, detail: [value: :string], doc: "The user changed the value."

    form_field name: :name, value: :value, errors: :errors

    picker :picker

    field :control do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        if value == nil or value == "", do: nil, else: format(value, :date, style: :medium)
      end
    end

    template ~PYRO"""
    <div>
      <div :part="box">
        <button
          type="button"
          :part="picker"
          tabindex="-1"
          aria-label={msg(:open)}
          disabled={disabled or read_only}
        >
          <Pyro.Components.Icon name="calendar" size={:sm} />
        </button>
        <input
          :part="control"
          :concept={field(:standard)}
          type="date"
          name={name}
          value={value}
          min={min}
          max={max}
          required={required}
          disabled={disabled}
          readonly={read_only}
          autofocus={autofocus}
          :on-input={emit(:input, value: target_value())}
        />
      </div>
    </div>
    """

    style ~CSS"""
    :host {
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

    [part~="box"] {
      position: relative;
      display: flex;
      align-items: center;
      inline-size: 100%;
    }

    /* The field concept draws the box; the icon sits at its start. */
    [part~="control"] {
      --_field-padding-inline: calc(--inset(control) + --size(icon_sm) + --space(2)) --inset(control);
      inline-size: 100%;
      margin: 0;
      font-family: inherit;
      font-variant-numeric: tabular-nums;
      line-height: 1.5;

      &:disabled {
        cursor: not-allowed;
      }
    }

    /* The icon opens the picker, so the browser's own goes. */
    [part~="control"]::-webkit-calendar-picker-indicator {
      display: none;
    }

    [part~="picker"] {
      position: absolute;
      inset-inline-start: calc(--inset(control) - --space(1));
      z-index: 1;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      padding: --space(1);
      border: 0;
      border-radius: --radius(small);
      background: none;
      color: --color(neutral, contrast_muted);
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }
    """

    messages do
      message :open, "Choose a date", doc: "The name of the icon that opens the picker."
    end

    stories do
      story :default do
        props label: "Brew day", name: "at", value: "2026-11-22", min: "2026-01-01"
        part :control
      end

      story :empty do
        props label: "Brew day", name: "at", required: true
        slots description: "When the batch starts."
      end

      story :german do
        locale "de"
        props label: "Brautag", name: "at", value: "2026-11-22"
        part :picker
      end

      story :view do
        props label: "Brew day", value: "2026-11-22", view: true
        no_part :control
      end
    end

    conformance do
      behavior "the icon focuses the input" do
        story :default
        click part: :picker
        focused part: :control
      end
    end
  end
end
