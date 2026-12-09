defmodule Pyro.Components.RangeInput do
  @moduledoc "A range of two values, a start and an end, of numbers, dates or date-times."
  use Pyro.Component, design: "design.json"

  @kind {:enum, [:number, :date, :datetime]}

  component :range_input do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A range of two values, a start and an end, of numbers, dates or date-times."

    guide """
    Use a range input for a range, such as the limits of a measure. `kind`
    is the kind of both ends: number, date or date-time. The caller owns
    `from` and `to`, the text of each end (`"2026-01-05"`, `"12.5"`). An
    empty end is nil, and open. A change of either end sends `change` with
    both.

    With `name`, the form sends the ends as `name[from]` and `name[to]`. In
    a LiveView form, pass `field={@form[:limits]}` for the id, the name and
    the errors, and `from` and `to` from the field's value.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."

    prop :name, :string,
      doc: "The name of the range in a form: its ends are `name[from]` and `name[to]`."

    prop :kind, @kind, default: :number, reflect?: true, doc: "The kind of both ends."
    prop :from, :string, doc: "The start, as text. Without it, the start is open."
    prop :to, :string, doc: "The end, as text. Without it, the end is open."
    prop :step, :string, doc: "The step of a number's ends, such as \"0.01\". Without it, any."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the input."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs both ends. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the input takes no input."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    slot :description, doc: "Help text under the label, such as the unit of the ends."

    event :change,
      detail: [from: {:optional, :string}, to: {:optional, :string}],
      doc: "The user changed an end: both ends, as text (none when empty)."

    form_field name: :name, errors: :errors

    field :from do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        if from == nil and to == nil, do: nil, else: (from || "") <> " – " <> (to || "")
      end
    end

    helper :input_type do
      arg :kind, @kind
      returns :string
      doc "The type of the inputs of a kind."
      examples [{[:number], "number"}, {[:date], "date"}, {[:datetime], "datetime-local"}]

      body do
        if kind == :date,
          do: "date",
          else: if(kind == :datetime, do: "datetime-local", else: "number")
      end
    end

    template ~PYRO"""
    <div>
      <div :part="box">
        <input
          :part="from"
          :concept={field(:standard)}
          type={input_type(kind)}
          name={if name != nil, do: name <> "[from]", else: nil}
          aria-label={msg(:from)}
          step={step}
          value={from}
          required={required}
          disabled={disabled}
          :on-change={emit(:change,
            from: if(target_value() == "", do: nil, else: target_value()),
            to: to
          )}
        />
        <span :part="separator" aria-hidden="true">–</span>
        <input
          :part="to"
          :concept={field(:standard)}
          type={input_type(kind)}
          name={if name != nil, do: name <> "[to]", else: nil}
          aria-label={msg(:to)}
          step={step}
          value={to}
          required={required}
          disabled={disabled}
          :on-change={emit(:change,
            from: from,
            to: if(target_value() == "", do: nil, else: target_value())
          )}
        />
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="box"] {
      display: flex;
      gap: --space(2);
      align-items: center;
    }

    [part~="from"], [part~="to"] {
      flex: 0 1 12rem;
      min-inline-size: 0;
    }

    [part~="separator"] {
      color: --color(neutral, contrast_muted);
    }
    """

    messages do
      message :from, "From", doc: "The accessible name of the start of the range."
      message :to, "To", doc: "The accessible name of the end of the range."
    end

    stories do
      story :default do
        props label: "Limits", name: "limits", from: "9.95", to: "10.05", step: "0.01"
        handles [:change]
        part :from
        part :to
      end

      story :dates do
        props label: "Shutdown", kind: :date, from: "2026-07-01", to: "2026-07-14"
        root attrs: [data_kind: "date"]
      end

      story :open_end do
        props label: "From", kind: :date, from: "2026-07-01"
      end

      story :invalid do
        props label: "Limits", required: true, errors: ["can't be blank"]
      end

      story :german do
        locale "de"
        props label: "Grenzen", from: "1", to: "2"
      end
    end

    conformance do
      behavior "a new start sends both ends" do
        story :default
        focus part: :from
        press "ArrowUp"
        press "Tab"
        emitted :change, from: "9.96", to: "10.05"
      end
    end
  end
end
