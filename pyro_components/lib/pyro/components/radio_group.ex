defmodule Pyro.Components.RadioGroup do
  @moduledoc "A group of radio buttons, one per option, for one value of a few."
  use Pyro.Component, design: "design.json"

  component :radio_group do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :line_height, :text_align]
    description "A group of radio buttons, one per option, for one value of a few."

    guide """
    Use a radio group when the user picks one of a few options that are
    worth reading side by side (up to about six; a Select for more). Set
    `label` for the legend and `options` (`[%{value: "ale", label: "Ale"}]`,
    each with an optional `description`). Past six options the radios flow
    into two columns. The arrow keys move between the options and choose
    one, as the browser does for radios of one name.

    In a LiveView form, pass `field={@form[:style]}`: the radios are named
    after the field and the form sends the chosen value. Outside a form,
    and in Solid, a choice sends `change` with the value, and `value` is the
    caller's. A `read_only` group shows its value and does not change.
    """

    prop :label, :string, text?: true, required?: true, doc: "The legend of the group."

    prop :name, :string,
      doc:
        "The name of the radios in the form. Without it, the group's own, so they stay one group."

    prop :value, :string, doc: "The chosen value; the caller's."

    prop :options,
         {:list, {:map, [value: :string, label: :string, description: {:optional, :string}]}},
         default: [],
         doc: "The options, in order: `value`, `label` and an optional `description`."

    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the radios."

    prop :required, :boolean,
      default: false,
      doc: "When true, the legend shows a mark, and the form needs a choice."

    prop :disabled, :boolean, default: false, doc: "When true, the radios take no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the group shows its value and does not change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the legend is for assistive technology only."

    prop :horizontal, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the options sit in a row that wraps, for short labels such as sizes."

    slot :description, doc: "Help text under the legend."

    event :change, detail: [value: :string], doc: "The user chose an option: its value."

    form_field name: :name, value: :value, errors: :errors

    read_only :read_only

    field :options do
      frame Pyro.Components.Field
      group true
      view Pyro.Components.Value

      display do
        join(Enum.map(Enum.filter(options, &(&1.value == value)), & &1.label), "")
      end
    end

    template ~PYRO"""
    <div>
      <div :part="options" role="radiogroup">
        <label :for={option <- options} :key={option.value} :part="option">
          <input
            :part="radio"
            type="radio"
            name={name || id_of(:options)}
            value={option.value}
            checked={value == option.value}
            required={required}
            disabled={disabled}
            :on-change={emit(:change, value: target_value())}
          />
          <span :part="text">
            <span :part="option_label">{option.label}</span>
            <span :if={option.description != nil} :part="option_description">{option.description}</span>
          </span>
        </label>
      </div>
      <p :if={Enum.empty?(options)} :part="empty">{msg(:empty)}</p>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="options"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
    }

    /* Past six options, two columns. */
    [part~="options"]:has(> :nth-child(7)) {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      column-gap: --space(4);
    }

    :host([data-horizontal]) [part~="options"] {
      display: flex;
      flex-direction: row;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
    }

    [part~="option"] {
      display: flex;
      gap: --space(2);
      align-items: flex-start;
      color: --color(neutral, contrast);
      font-size: --font-size(small);
      line-height: 1.25;
      cursor: pointer;
    }

    [part~="radio"] {
      flex: none;
      inline-size: --size(icon);
      block-size: --size(icon);
      margin: 0;
      accent-color: --color(primary, accent);
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }

    [part~="text"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
    }

    [part~="option-description"] {
      color: --color(neutral, contrast_muted);
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    :host([data-read-only]) [part~="option"], :host([data-read-only]) [part~="radio"] {
      cursor: default;
    }
    """

    messages do
      message :empty, "No options", doc: "The text of a group with no options."
    end

    stories do
      story :default do
        props label: "Style",
              name: "style",
              value: "ale",
              options: [
                %{value: "ale", label: "Ale"},
                %{value: "lager", label: "Lager", description: "Bottom-fermented, cold"},
                %{value: "wheat", label: "Wheat beer"}
              ]

        handles [:change]
        part :options
        part :radio
        text :option_description, "Bottom-fermented, cold"
      end

      story :horizontal do
        props label: "Size",
              name: "size",
              horizontal: true,
              value: "m",
              options: [
                %{value: "s", label: "0.2 l"},
                %{value: "m", label: "0.33 l"},
                %{value: "l", label: "0.5 l"}
              ]

        root attrs: [data_horizontal: true]
      end

      story :invalid do
        props label: "Style",
              name: "style",
              required: true,
              errors: ["Choose a style."],
              options: [%{value: "ale", label: "Ale"}, %{value: "lager", label: "Lager"}]
      end

      story :empty do
        props label: "Style"
        text :empty, "No options"
      end

      story :german do
        locale "de"
        props label: "Sorte"
        text :empty, "Keine Optionen"
      end
    end

    conformance do
      behavior "a click on an option sends its value" do
        story :default
        click text: "Wheat beer"
        emitted :change, value: "wheat"
      end

      behavior "the arrow keys move to the next option and choose it" do
        story :default
        focus part: :radio
        press "ArrowDown"
        emitted :change, value: "lager"
      end
    end
  end
end
