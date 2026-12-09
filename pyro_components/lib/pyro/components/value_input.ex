defmodule Pyro.Components.ValueInput do
  @moduledoc "The value input of one filter condition, for the type of its field."
  use Pyro.Component, design: "design.json"

  component :value_input do
    composite? true
    propagate [:color, :cursor, :font, :font_size, :font_weight, :line_height, :text_align]
    description "The value input of one filter condition, for the type of its field."

    guide """
    A filter editor renders a value input for each condition; use it alone
    for another form of one value. `type` is the type of the field and
    picks the input: a select for "enum" (a checkbox group when
    `multiple`), Yes, No or Any for "boolean", a date, a date and time or
    a time input for "date", "datetime" (also "naive_datetime" and
    "utc_datetime") and "time", a number input for "integer", "float",
    "decimal" and "number", a combobox for "relationship" and for
    `multiple` text, else a text input. `options` holds the choices of an
    enum and the found records of a relationship.

    Values are text: `value` for one, `values` for several; a boolean is
    "true" or "false", and nil is any. Each change sends `change` with
    both: `values` is the list of chosen values and `value` the first of
    them (nil when there is none). A combobox shows the chosen values that
    are among `options`, so keep the chosen records (and the typed texts)
    in it. Typing in the combobox sends `search` with the text; set
    `options` from the results. An option's `count` (the records that it
    finds, a facet count) shows after its label; for "boolean", the options
    "true" and "false" carry only the counts of Yes and No. `label` is the
    hidden name of the input,
    such as "Value of Status". `describedby` gives the ids of the caller's
    texts about the value, such as its error, which the control's
    `aria-describedby` names.

    In a form, `name` names the value (`[]` follows it for several values),
    and `errors` show under the input. In LiveView, `field={@form[:value]}`
    fills the id, the name, the value and, once the user has used the
    field, its errors; with `multiple`, pass `values` yourself.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The hidden name of the input, such as \"Value of Status\"."

    prop :name, :string,
      doc:
        "The name of the value in a form (`[]` follows it for several values). The Yes, No and Any radios' group takes `label` without it; unique on the page."

    prop :errors, {:list, :string},
      default: [],
      doc: "The errors of the value, which show under the input."

    prop :type, :string,
      default: "string",
      doc: "The type of the field, such as enum, boolean, date, integer or relationship."

    prop :value, :string, doc: "The value, as text; a boolean is \"true\" or \"false\"."

    prop :values, {:list, :string},
      default: [],
      doc: "The values, with `multiple`."

    prop :describedby, :string,
      doc:
        "Ids of elements that describe the value (space separated), such as the caller's error; the control gets them in `aria-describedby`."

    prop :multiple, :boolean,
      default: false,
      doc: "When true, the value is a list (is any of): `values`."

    prop :options,
         {:list,
          {:map,
           [
             value: :string,
             label: :string,
             description: {:optional, :string},
             count: {:optional, :integer}
           ]}},
         default: [],
         doc: "The choices of an enum, or the found records of a relationship."

    event :change,
      detail: [value: {:optional, :string}, values: {:list, :string}],
      doc: "The user changed the value: `values` holds the chosen values, `value` the first."

    event :search,
      detail: [query: :string],
      doc: "The user typed in the combobox. Search the text and set `options`."

    form_field name: :name, value: :value, errors: :errors

    helper :kind_of do
      arg :type, :string
      arg :multiple, :boolean

      returns {:enum,
               [
                 :select,
                 :checkboxes,
                 :tri_state,
                 :date,
                 :datetime,
                 :time,
                 :number,
                 :combobox,
                 :text
               ]}

      doc "The input of a type of field."

      examples [
        {["enum", false], :select},
        {["enum", true], :checkboxes},
        {["boolean", false], :tri_state},
        {["date", false], :date},
        {["utc_datetime", false], :datetime},
        {["time", false], :time},
        {["decimal", false], :number},
        {["relationship", false], :combobox},
        {["string", true], :combobox},
        {["string", false], :text}
      ]

      body do
        if type == "enum",
          do: if(multiple, do: :checkboxes, else: :select),
          else:
            if(type == "boolean",
              do: :tri_state,
              else:
                if(type == "date",
                  do: :date,
                  else:
                    if(type in ["datetime", "naive_datetime", "utc_datetime"],
                      do: :datetime,
                      else:
                        if(type == "time",
                          do: :time,
                          else:
                            if(type in ["integer", "float", "decimal", "number"],
                              do: :number,
                              else:
                                if(type == "relationship" or multiple, do: :combobox, else: :text)
                            )
                        )
                    )
                )
            )
      end
    end

    template ~PYRO"""
    <div>
      <Pyro.Components.Select
        :if={kind_of(type, multiple) == :select}
        :part="select"
        id={id_of(:select)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name}
        options={options}
        value={value}
        prompt={msg(:choose)}
        :on-change={emit(:change,
          value: detail(:value),
          values: if(detail(:value) == nil, do: [], else: [detail(:value)])
        )}
      />
      <Pyro.Components.CheckboxGroup
        :if={kind_of(type, multiple) == :checkboxes}
        :part="checkboxes"
        id={id_of(:checkboxes)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={if name == nil, do: nil, else: name <> "[]"}
        options={options}
        value={values}
        :on-change={emit(:change, value: List.first(detail(:value)), values: detail(:value))}
      />
      <Pyro.Components.TriState
        :if={kind_of(type, multiple) == :tri_state}
        :part="tri_state"
        id={id_of(:tri_state)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name || label}
        yes_count={List.first(Enum.map(Enum.filter(options, &(&1.value == "true")), & &1.count))}
        no_count={List.first(Enum.map(Enum.filter(options, &(&1.value == "false")), & &1.count))}
        value={if value == nil, do: nil, else: value == "true"}
        :on-change={emit(:change,
          value:
            if(detail(:value) == nil, do: nil, else: if(detail(:value), do: "true", else: "false")),
          values:
            if(detail(:value) == nil, do: [], else: [if(detail(:value), do: "true", else: "false")])
        )}
      />
      <Pyro.Components.DateInput
        :if={kind_of(type, multiple) == :date}
        :part="date"
        id={id_of(:date)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name}
        value={value}
        :on-input={emit(:change,
          value: if(detail(:value) == "", do: nil, else: detail(:value)),
          values: if(detail(:value) == "", do: [], else: [detail(:value)])
        )}
      />
      <Pyro.Components.DatetimeInput
        :if={kind_of(type, multiple) == :datetime}
        :part="datetime"
        id={id_of(:datetime)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name}
        value={value}
        :on-input={emit(:change,
          value: if(detail(:value) == "", do: nil, else: detail(:value)),
          values: if(detail(:value) == "", do: [], else: [detail(:value)])
        )}
      />
      <Pyro.Components.TimeInput
        :if={kind_of(type, multiple) == :time}
        :part="time"
        id={id_of(:time)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name}
        value={value}
        :on-input={emit(:change,
          value: if(detail(:value) == "", do: nil, else: detail(:value)),
          values: if(detail(:value) == "", do: [], else: [detail(:value)])
        )}
      />
      <Pyro.Components.TextInput
        :if={kind_of(type, multiple) == :number}
        :part="number"
        id={id_of(:number)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name}
        type={:number}
        step={if type == "integer", do: "1", else: "any"}
        value={value}
        :on-input={emit(:change,
          value: if(detail(:value) == "", do: nil, else: detail(:value)),
          values: if(detail(:value) == "", do: [], else: [detail(:value)])
        )}
      />
      <Pyro.Components.Combobox
        :if={kind_of(type, multiple) == :combobox}
        :part="combobox"
        id={id_of(:combobox)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={if name == nil or not multiple, do: name, else: name <> "[]"}
        multiple={multiple}
        free_text={type != "relationship"}
        options={options}
        selected={Enum.filter(options, fn option ->
          if multiple,
            do: Enum.any?(values, &(&1 == option.value)),
            else: option.value == value
        end)}
        :on-change={emit(:change,
          value: List.first(Enum.map(detail(:value), & &1.value)),
          values: Enum.map(detail(:value), & &1.value)
        )}
        :on-search={emit(:search, query: detail(:text))}
      />
      <Pyro.Components.TextInput
        :if={kind_of(type, multiple) == :text}
        :part="text"
        id={id_of(:text)}
        label={label}
        hide_label
        describedby={describedby}
        errors={errors}
        name={name}
        value={value}
        :on-input={emit(:change,
          value: if(detail(:value) == "", do: nil, else: detail(:value)),
          values: if(detail(:value) == "", do: [], else: [detail(:value)])
        )}
      />
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }
    """

    messages do
      message :choose, "Choose…", doc: "The empty option of the select of an enum."
    end

    stories do
      story :default do
        props label: "Value of Name", value: "Hopfen"
        handles [:change]
      end

      story :enum do
        props label: "Value of Status",
              type: "enum",
              value: "brewing",
              options: [
                %{value: "brewing", label: "Brewing"},
                %{value: "fermenting", label: "Fermenting"},
                %{value: "conditioning", label: "Conditioning"}
              ]

        handles [:change]
      end

      story :any_of do
        props label: "Value of Status",
              type: "enum",
              multiple: true,
              values: ["fermenting"],
              options: [
                %{value: "brewing", label: "Brewing"},
                %{value: "fermenting", label: "Fermenting"}
              ]

        handles [:change]
      end

      story :any_of_counts do
        description "Facet counts after the labels."

        props label: "Value of Status",
              type: "enum",
              multiple: true,
              values: [],
              options: [
                %{value: "brewing", label: "Brewing", count: 4},
                %{value: "fermenting", label: "Fermenting", count: 1250}
              ]

        handles [:change]
      end

      story :boolean_counts do
        props label: "Value of Active",
              type: "boolean",
              options: [
                %{value: "true", label: "Yes", count: 7},
                %{value: "false", label: "No", count: 2}
              ]

        handles [:change]
      end

      story :number do
        props label: "Value of ABV", type: "decimal", value: "5.2"
        handles [:change]
      end

      story :date do
        props label: "Value of Brewed on", type: "date", value: "2026-11-05"
        handles [:change]
      end

      story :boolean do
        props label: "Value of Active", type: "boolean", value: "true"
        handles [:change]
      end

      story :relationship do
        props label: "Value of Brewer",
              type: "relationship",
              value: "u1",
              options: [%{value: "u1", label: "Ada"}, %{value: "u2", label: "Grace"}]

        handles [:change, :search]
      end

      story :tags do
        props label: "Value of Hops",
              multiple: true,
              values: ["Citra"],
              options: [%{value: "Citra", label: "Citra"}]

        handles [:change, :search]
      end

      story :described do
        description "The caller's error, tied to the control."
        props label: "Value of Name", describedby: "name-error"
        handles [:change]
      end

      story :german do
        locale "de"

        props label: "Wert von Status",
              type: "enum",
              options: [
                %{value: "brewing", label: "Brauen"},
                %{value: "fermenting", label: "Gären"}
              ]
      end
    end

    conformance do
      behavior "a select's choice sends change with the value" do
        story :enum
        focus text: "Brewing"
        press "ArrowDown"
        emitted :change, value: "fermenting", values: ["fermenting"]
      end

      behavior "a checkbox sends change with the values" do
        story :any_of
        click text: "Brewing"
        emitted :change, value: "brewing", values: ["brewing", "fermenting"]
      end

      behavior "a checkbox with a count sends change with its value" do
        story :any_of_counts
        click text: "Fermenting"
        emitted :change, value: "fermenting", values: ["fermenting"]
      end

      behavior "the combobox's choice sends change, and typing sends search" do
        story :relationship
        click part: :combobox
        press "ArrowDown"
        press "ArrowDown"
        press "Enter"
        emitted :change, value: "u1", values: ["u1"]
        press "x"
        emitted :search, query: "Adax"
      end
    end
  end
end
