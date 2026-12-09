defmodule Pyro.Components.DurationInput do
  @moduledoc "A duration: a number and a unit, which a form sends as ISO 8601."
  use Pyro.Component, design: "design.json"

  @unit {:enum, [:minute, :hour, :day, :week, :month, :year]}

  component :duration_input do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "A duration: a number and a unit, which a form sends as ISO 8601."

    guide """
    Use a duration input for a span of time, such as a lagering time or a
    reminder's lead (an interval field). The user types a whole number and
    picks its unit from `units`. `amount` and `unit` are the caller's: a
    change of either sends `change` with both, the amount as a number
    (none when the field is empty) and the unit's name.

    With `name`, a hidden input carries the duration as ISO 8601 (`PT90M`,
    `P3D`, `P2W`), which `Duration.from_iso8601/1` reads. In a LiveView form,
    pass `field={@form[:lagering]}` for the id, the name and the errors, and
    `amount` and `unit` from the field's value.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label of the input."

    prop :name, :string,
      doc: "The name of the hidden input that carries the ISO 8601 duration in a form."

    prop :amount, :integer, doc: "The number of units. Without it, the field is empty."
    prop :unit, @unit, default: :hour, doc: "The unit of `amount`."

    prop :units, {:list, @unit},
      default: [:minute, :hour, :day],
      doc: "The units that the user can pick, in order."

    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the input."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs a value. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the input takes no input."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    slot :description, doc: "Help text under the label, such as the longest duration."

    event :change,
      detail: [amount: {:optional, :integer}, unit: :string],
      doc: "The user changed the number or the unit: the amount (none when empty) and the unit."

    form_field name: :name, errors: :errors

    field :amount do
      frame Pyro.Components.Field
      view Pyro.Components.Value

      display do
        if amount == nil, do: nil, else: Integer.to_string(amount) <> " " <> msg(unit_key(unit))
      end
    end

    helper :iso do
      arg :amount, :integer
      arg :unit, @unit
      returns :string
      doc ~S|The ISO 8601 duration of an amount of a unit, such as "PT90M" or "P3D".|

      examples [
        {[90, :minute], "PT90M"},
        {[2, :hour], "PT2H"},
        {[3, :day], "P3D"},
        {[2, :week], "P2W"},
        {[6, :month], "P6M"},
        {[1, :year], "P1Y"}
      ]

      body do
        if unit in [:minute, :hour],
          do: "PT" <> Integer.to_string(amount) <> unit_letter(unit),
          else: "P" <> Integer.to_string(amount) <> unit_letter(unit)
      end
    end

    # The letter of a unit in an ISO 8601 duration.
    helper :unit_letter do
      arg :unit, @unit
      returns :string
      private? true

      body do
        if unit in [:minute, :month],
          do: "M",
          else:
            if(unit == :hour,
              do: "H",
              else: if(unit == :day, do: "D", else: if(unit == :week, do: "W", else: "Y"))
            )
      end
    end

    helper :unit_key do
      arg :unit, @unit
      returns :string
      doc "The key of the message that names a unit, such as \"minutes\"."
      examples [{[:minute], "minutes"}, {[:year], "years"}]

      body do
        if unit == :minute,
          do: "minutes",
          else:
            if(unit == :hour,
              do: "hours",
              else:
                if(unit == :day,
                  do: "days",
                  else:
                    if(unit == :week,
                      do: "weeks",
                      else: if(unit == :month, do: "months", else: "years")
                    )
                )
            )
      end
    end

    template ~PYRO"""
    <div>
      <input
        :if={name != nil}
        type="hidden"
        name={name}
        value={if amount != nil, do: iso(amount, unit), else: ""}
        disabled={disabled}
      />
      <div :part="box">
        <input
          :part="amount"
          :concept={field(:standard)}
          type="number"
          inputmode="numeric"
          min="0"
          step="1"
          value={if amount != nil, do: Integer.to_string(amount), else: nil}
          required={required}
          disabled={disabled}
          :on-change={emit(:change,
            amount: if(target_value() == "", do: nil, else: String.to_integer(target_value())),
            unit: unit
          )}
        />
        <select
          :part="unit"
          :concept={field(:standard)}
          aria-label={msg(:unit)}
          value={unit}
          disabled={disabled}
          :on-change={emit(:change, amount: amount, unit: target_value())}
        >
          <option
            :for={u <- units}
            :key={unit_key(u)}
            :part="unit_option"
            value={u}
            selected={u == unit}
          >
            {msg(unit_key(u))}
          </option>
        </select>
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

    [part~="amount"] {
      flex: 0 1 8rem;
      min-inline-size: 0;
    }

    [part~="unit"] {
      flex: 0 1 auto;
    }
    """

    messages do
      message :unit, "Unit", doc: "The accessible name of the unit's select."
      message :minutes, "minutes", doc: "The unit minutes, in the unit's select."
      message :hours, "hours", doc: "The unit hours, in the unit's select."
      message :days, "days", doc: "The unit days, in the unit's select."
      message :weeks, "weeks", doc: "The unit weeks, in the unit's select."
      message :months, "months", doc: "The unit months, in the unit's select."
      message :years, "years", doc: "The unit years, in the unit's select."
    end

    stories do
      story :default do
        props label: "Lagering", name: "lagering", amount: 3, unit: :week, units: [:day, :week]
        handles [:change]
        part :amount
        part :unit
        text :unit_option, "days"
      end

      story :empty do
        props label: "Reminder", units: [:minute, :hour]
        part :amount
      end

      story :invalid do
        props label: "Lagering", required: true, errors: ["can't be blank"], unit: :day
      end

      story :german do
        locale "de"
        props label: "Lagerzeit", amount: 2, unit: :month, units: [:week, :month, :year]
        text :unit_option, "Wochen"
      end
    end

    conformance do
      behavior "a new number sends it with the unit" do
        story :default
        focus part: :amount
        press "ArrowUp"
        press "Tab"
        emitted :change, amount: 4, unit: "week"
      end
    end
  end
end
