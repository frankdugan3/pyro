defmodule Pyro.Components.TriState do
  @moduledoc "A choice of yes, no or any, for a value that is true, false or not set."
  use Pyro.Component, design: "design.json"

  component :tri_state do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :line_height, :text_align]
    description "A choice of yes, no or any, for a value that is true, false or not set."

    guide """
    A group of three radios, Yes, No and Any, such as for a filter that
    may not care. Set `label` for the group's legend; `yes_label`,
    `no_label` and `any_label` replace the words. In a LiveView form, pass
    `field={@form[:active]}`: the form gets "true", "false" or "". Outside
    a form, and in Solid, a choice sends `change` with true, false or nil,
    and `value` is the caller's. A `read_only` group shows its value and
    does not change.
    """

    prop :label, :string, text?: true, required?: true, doc: "The legend of the group."
    prop :name, :string, doc: "The name of the radios in the form."
    prop :value, :boolean, doc: "true (Yes), false (No) or nil (Any); the caller's."
    prop :yes_label, :string, text?: true, doc: "The word for true. \"Yes\" without it."
    prop :no_label, :string, text?: true, doc: "The word for false. \"No\" without it."
    prop :any_label, :string, text?: true, doc: "The word for nil. \"Any\" without it."

    prop :yes_count, :integer,
      doc: "The records that true finds (a facet count), shown after Yes."

    prop :no_count, :integer, doc: "The records that false finds (a facet count), shown after No."

    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the radios."

    prop :describedby, :string,
      doc:
        "Ids of elements that also describe the control (space separated), such as an error that the caller shows."

    prop :disabled, :boolean, default: false, doc: "When true, the radios take no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the group shows its value and does not change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the legend is for assistive technology only."

    slot :description, doc: "Help text under the legend."

    event :change,
      detail: [value: {:optional, :boolean}],
      doc: "The user chose: true, false, or nil for any."

    form_field name: :name, errors: :errors

    read_only :read_only

    field :options do
      frame Pyro.Components.Field
      group true
      view Pyro.Components.Value

      display do
        if value == nil,
          do: nil,
          else:
            if(value,
              do: if(yes_label == nil, do: msg(:yes), else: yes_label),
              else: if(no_label == nil, do: msg(:no), else: no_label)
            )
      end
    end

    template ~PYRO"""
    <div>
      <div :part="options">
        <label :part="option yes_option">
          <input
            :part="radio yes"
            type="radio"
            name={name || id_of(:options)}
            value="true"
            checked={value == true}
            disabled={disabled}
            :on-change={emit(:change,
              value: if(target_value() == "", do: nil, else: target_value() == "true")
            )}
          />
          <span>{yes_label || msg(:yes)}</span>
          <span :if={yes_count != nil} :part="yes_count">{format(yes_count, :number)}</span>
        </label>
        <label :part="option no_option">
          <input
            :part="radio no"
            type="radio"
            name={name || id_of(:options)}
            value="false"
            checked={value == false}
            disabled={disabled}
            :on-change={emit(:change,
              value: if(target_value() == "", do: nil, else: target_value() == "true")
            )}
          />
          <span>{no_label || msg(:no)}</span>
          <span :if={no_count != nil} :part="no_count">{format(no_count, :number)}</span>
        </label>
        <label :part="option any_option">
          <input
            :part="radio any"
            type="radio"
            name={name || id_of(:options)}
            value=""
            checked={value == nil}
            disabled={disabled}
            :on-change={emit(:change,
              value: if(target_value() == "", do: nil, else: target_value() == "true")
            )}
          />
          <span>{any_label || msg(:any)}</span>
        </label>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="options"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(1) --space(4);
    }

    [part~="option"] {
      display: inline-flex;
      gap: --space(2);
      align-items: center;
      color: --color(neutral, contrast);
      font-size: --font-size(small);
      line-height: 1.25;
      cursor: pointer;
    }

    [part~="radio"] {
      inline-size: --size(icon);
      block-size: --size(icon);
      margin: 0;
      accent-color: --color(primary, accent);
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }

    /* A count of the records (a facet count), like FilterBar's. */
    [part~="yes-count"], [part~="no-count"] {
      min-inline-size: --space(5);
      padding-inline: --space(1);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-variant-numeric: tabular-nums;
      text-align: center;
    }

    :host([data-read-only]) [part~="option"], :host([data-read-only]) [part~="radio"] {
      cursor: default;
    }
    """

    messages do
      message :yes, "Yes", doc: "The choice for true."
      message :no, "No", doc: "The choice for false."
      message :any, "Any", doc: "The choice for no value, such as a filter that does not care."
    end

    stories do
      story :default do
        props label: "Filtered", name: "filtered"
        handles [:change]
        part :options
      end

      story :yes do
        props label: "Filtered", name: "filtered", value: true
        handles [:change]
      end

      story :counts do
        description "Facet counts: the records that Yes and No find."
        props label: "Filtered", name: "filtered", yes_count: 12, no_count: 3
        text :yes_count, "12"
        text :no_count, "3"
      end

      story :read_only do
        props label: "Filtered", name: "filtered", value: false, read_only: true
        handles [:change]
      end

      story :german do
        locale "de"
        props label: "Gefiltert", name: "filtered", value: true
        slots description: "Nur gefilterte Chargen."
      end
    end

    conformance do
      behavior "a choice sends change, and the caller's value stays" do
        story :yes
        click part: :no
        emitted :change, value: false
        property part: :yes, checked: true
      end

      behavior "a read-only group does not change" do
        story :read_only
        click part: :yes
        not_emitted :change
        property part: :no, checked: true
      end
    end
  end
end
