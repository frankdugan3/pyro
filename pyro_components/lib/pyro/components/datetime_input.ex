defmodule Pyro.Components.DatetimeInput do
  @moduledoc "A native datetime input for a date and a time, with an icon that opens the picker."
  use Pyro.Component, design: "design.json"

  component :datetime_input do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A native input for a date and a time, with an icon that opens the picker."

    guide """
    The value is a UTC instant, such as 2026-11-22T08:30:00Z: the input
    shows its wall time in `time_zone`, or the page's zone, and the browser
    shows that in its own locale (a native control takes no `format`).
    With `kind: :naive`, the value is a naive date-time, such as
    2026-11-22T09:30:00, shown as written. With a `time_zone`, its name
    shows beside the input, so the user knows it is not their own. A wall
    time in a DST gap moves forward; an ambiguous one takes the earlier
    offset. `min` and `max` are wall times, such as 2026-11-22T09:30. The
    step is a minute, or a second with `precision: :second`. A press on
    the icon opens the browser's picker.

    A hidden input carries the value under `name`, so a form submits UTC.
    In a LiveView form, pass `field={@form[:at]}`. Outside a form, and in
    Solid, the input sends `input` and `change` with the new value, and
    `value` is the caller's.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."
    prop :name, :string, doc: "The name of the value in the form."

    prop :value, :string,
      doc:
        "The value, a UTC instant such as 2026-11-22T08:30:00Z (a naive date-time with `kind: :naive`). Without it, the value is the user's."

    prop :kind, {:enum, [:instant, :naive]},
      default: :instant,
      doc:
        "`:instant`, a UTC instant shown in the zone, or `:naive`, a date-time shown as written."

    prop :time_zone, :string,
      doc:
        "The zone of the wall time, an IANA name, whose name shows beside the input. The page's zone when not set."

    prop :precision, {:enum, [:minute, :second]},
      default: :minute,
      doc: "The step of the input: a minute or a second."

    prop :min, :string, doc: "The earliest wall time, such as 2026-11-22T09:30."
    prop :max, :string, doc: "The latest wall time, such as 2026-11-22T09:30."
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

    event :input, detail: [value: :string], doc: "The user changed the value, in UTC."
    event :change, detail: [value: :string], doc: "The user committed the value, in UTC."

    form_field name: :name, value: :value, errors: :errors

    picker :picker

    field :control do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        if value == nil or value == "",
          do: nil,
          else: format(value, :datetime, date: :medium, time: :short)
      end
    end

    zoned :canonical do
      value :value
      control :control
      time_zone :time_zone
      kind :kind
      emit [:input, :change]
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
          type="datetime-local"
          min={min}
          max={max}
          step={if precision == :second, do: "1", else: "60"}
          required={required}
          disabled={disabled}
          readonly={read_only}
          autofocus={autofocus}
        />
        <span :if={time_zone != nil} :part="zone">{time_zone}</span>
      </div>
      <input :part="canonical" type="hidden" name={name} value={value || ""} />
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

    /* The zone of the wall time, when it is not the page's. */
    [part~="zone"] {
      flex: none;
      margin-inline-start: --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      white-space: nowrap;
    }
    """

    messages do
      message :open, "Choose a date and time", doc: "The name of the icon that opens the picker."
    end

    stories do
      story :default do
        props label: "Bottling",
              name: "at",
              value: "2026-11-22T08:30:00Z",
              min: "2026-01-01T00:00"

        part :control
        part :canonical
        no_part :zone
      end

      story :time_zone do
        props label: "Bottling",
              name: "at",
              value: "2026-11-22T08:30:00Z",
              time_zone: "America/New_York"

        text :zone, "America/New_York"
      end

      story :page_zone do
        time_zone "Europe/Berlin"
        props label: "Bottling", name: "at", value: "2026-11-22T08:30:00Z"
        no_part :zone
      end

      story :naive do
        props label: "Bottling", name: "at", value: "2026-11-22T09:30:00", kind: :naive
        part :canonical
      end

      story :seconds do
        props label: "Bottling", name: "at", value: "2026-11-22T08:30:15Z", precision: :second
        part :control
      end

      story :empty do
        props label: "Bottling", name: "at", required: true
        slots description: "When the batch starts."
      end

      story :german do
        locale "de"
        props label: "Abfüllung", name: "at", value: "2026-11-22T08:30:00Z"
        part :picker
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
