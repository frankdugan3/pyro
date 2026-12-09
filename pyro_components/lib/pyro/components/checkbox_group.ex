defmodule Pyro.Components.CheckboxGroup do
  @moduledoc "A group of checkboxes, one per option, for a list of values."
  use Pyro.Component, design: "design.json"

  component :checkbox_group do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :line_height, :text_align]
    description "A group of checkboxes, one per option, for a list of values."

    guide """
    Set `label` for the legend and `options` (`[%{value: "hops", label:
    "Hops"}]`, each with an optional `description`). Past six options the
    boxes flow into two columns. In a LiveView form, pass
    `field={@form[:tags]}`: the boxes are named `tags[]`, and a hidden
    empty value marks the group, so a form with no box checked still
    sends the field (drop the empty string when you cast it). Outside a
    form, and in Solid, a click sends `change` with the checked values in
    the order of the options, and `value` is the caller's. A `read_only`
    group shows its values and does not change.
    """

    prop :label, :string, text?: true, required?: true, doc: "The legend of the group."
    prop :name, :string, doc: "The name of the boxes in the form, such as `tags[]`."
    prop :value, {:list, :string}, default: [], doc: "The checked values; the caller's."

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
         doc:
           "The options, in order: `value`, `label`, an optional `description`, and an optional `count` (the records that the option finds, a facet count) shown after the label."

    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the boxes."

    prop :describedby, :string,
      doc:
        "Ids of elements that also describe the control (space separated), such as an error that the caller shows."

    prop :required, :boolean,
      default: false,
      doc: "When true, the legend shows a mark: the form needs a box checked."

    prop :disabled, :boolean, default: false, doc: "When true, the boxes take no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the group shows its values and does not change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the legend is for assistive technology only."

    slot :description, doc: "Help text under the legend."

    event :change,
      detail: [value: {:list, :string}],
      doc: "The user checked or unchecked a box: the checked values, in the order of the options."

    form_field name: :name, value: :value, errors: :errors, multiple: true

    read_only :read_only

    field :options do
      frame Pyro.Components.Field
      group true
      view Pyro.Components.Value

      display do
        join(
          Enum.map(
            Enum.filter(options, fn o -> Enum.any?(value, &(&1 == o.value)) end),
            & &1.label
          ),
          ", "
        )
      end
    end

    template ~PYRO"""
    <div>
      <input :if={name != nil} type="hidden" name={name} value="" disabled={disabled} />
      <div :part="options">
        <label :for={option <- options} :part="option">
          <input
            :part="box"
            type="checkbox"
            name={name}
            value={option.value}
            checked={Enum.any?(value, &(&1 == option.value))}
            disabled={disabled}
            :on-change={emit(:change,
              value:
                Enum.map(
                  Enum.filter(options, fn other ->
                    if other.value == target_value(),
                      do: target_checked(),
                      else: Enum.any?(value, &(&1 == other.value))
                  end),
                  & &1.value
                )
            )}
          />
          <span :part="text">
            <span :part="option_label">{option.label}</span>
            <span :if={option.description != nil} :part="option_description">{option.description}</span>
          </span>
          <span :if={option.count != nil} :part="option_count">{format(option.count, :number)}</span>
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

    [part~="option"] {
      display: flex;
      gap: --space(2);
      align-items: flex-start;
      color: --color(neutral, contrast);
      font-size: --font-size(small);
      line-height: 1.25;
      cursor: pointer;
    }

    [part~="box"] {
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

    /* A count of the option's records (a facet count), like FilterBar's. */
    [part~="option-count"] {
      min-inline-size: --space(5);
      margin-inline-start: auto;
      padding-inline: --space(1);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
      text-align: center;
    }

    [part~="empty"] {
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    :host([data-read-only]) [part~="option"], :host([data-read-only]) [part~="box"] {
      cursor: default;
    }
    """

    messages do
      message :empty, "No options", doc: "The text of a group with no options."
    end

    stories do
      story :default do
        props label: "Ingredients",
              name: "ingredients[]",
              value: ["hops"],
              options: [
                %{value: "malt", label: "Malt"},
                %{value: "hops", label: "Hops", description: "Cascade and Citra"},
                %{value: "yeast", label: "Yeast"}
              ]

        handles [:change]
        part :options
      end

      story :columns do
        props label: "Styles",
              value: ["ipa", "stout"],
              options: [
                %{value: "pale", label: "Pale ale"},
                %{value: "ipa", label: "IPA"},
                %{value: "stout", label: "Stout"},
                %{value: "porter", label: "Porter"},
                %{value: "lager", label: "Lager"},
                %{value: "pils", label: "Pilsner"},
                %{value: "weizen", label: "Weizen"}
              ]
      end

      story :empty do
        props label: "Ingredients"
        text :empty, "No options"
      end

      story :german do
        locale "de"
        props label: "Zutaten"
        text :empty, "Keine Optionen"
      end
    end

    conformance do
      behavior "a click sends the checked values in option order, and the caller's stay" do
        story :default
        click text: "Malt"
        emitted :change, value: ["malt", "hops"]
        property part: :box, checked: false
      end
    end
  end
end
