defmodule Pyro.Components.Checkbox do
  @moduledoc "A checkbox with its label after it, help text and errors."
  use Pyro.Component, design: "design.json"

  component :checkbox do
    composite? true
    propagate [:color, :cursor, :font_size, :font_weight, :line_height, :text_align]
    description "A checkbox with its label after it, help text and errors."

    guide """
    Set `label`; it follows the box, and a click on it checks the box too.
    In a LiveView form, pass `field={@form[:agree]}`: an unchecked box
    sends "false" through a hidden input, as `core_components` does.
    Outside a form, and in Solid, a click sends `change` with the new
    state, and `checked` is the caller's. A `read_only` box shows its
    state and does not change.
    """

    prop :label, :string, text?: true, required?: true, doc: "The label, after the box."
    prop :name, :string, doc: "The name of the box in the form."
    prop :checked, :boolean, default: false, doc: "Whether the box is checked; the caller's."
    prop :errors, {:list, :string}, default: [], doc: "The errors, which show under the label."

    prop :required, :boolean,
      default: false,
      doc: "When true, the form needs the box checked. The label shows a mark."

    prop :disabled, :boolean, default: false, doc: "When true, the box takes no input."

    prop :read_only, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the box shows its state and does not change."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :autofocus, :boolean,
      default: false,
      doc: "When true, the box takes the focus when it shows."

    slot :description, doc: "Help text under the label."

    event :change, detail: [value: :boolean], doc: "The user checked or unchecked the box."

    form_field name: :name, checked: :checked, errors: :errors

    read_only :read_only

    field :control do
      frame Pyro.Components.Field
      inline true
      view Pyro.Components.Value

      display do
        if checked, do: msg(:yes), else: msg(:no)
      end
    end

    messages do
      message :yes, "Yes", doc: "The value of a checked checkbox in view mode."
      message :no, "No", doc: "The value of an unchecked checkbox in view mode."
    end

    template ~PYRO"""
    <div>
      <input :if={name != nil} type="hidden" name={name} value="false" disabled={disabled} />
      <span :part="box">
        <input
          :part="control"
          type="checkbox"
          name={name}
          value="true"
          checked={checked}
          required={required}
          disabled={disabled}
          autofocus={autofocus}
          aria-readonly={read_only and "true"}
          :on-change={emit(:change, value: target_checked())}
        />
      </span>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
      min-inline-size: 0;
    }

    [part~="box"] {
      display: inline-flex;
      align-items: center;
      block-size: 1lh;
      font-size: --font-size(small);
      line-height: 1.25;
    }

    [part~="control"] {
      inline-size: --size(icon);
      block-size: --size(icon);
      margin: 0;
      accent-color: --color(primary, accent);
      cursor: pointer;

      &:disabled {
        cursor: not-allowed;
      }
    }

    [part~="control"]:is([aria-invalid="true"]) {
      outline: solid --border-width(control) --color(danger, accent);
      outline-offset: --border-width(control);
    }

    :host([data-read-only]) [part~="control"] {
      opacity: 0.7;
      cursor: default;
    }
    """

    stories do
      story :default do
        props label: "Notify the team", name: "notify"
        handles [:change]
        part :control
      end

      story :checked do
        props label: "Notify the team", name: "notify", checked: true, read_only: true
        handles [:change]
        root attrs: [data_read_only: true]
      end

      story :errors do
        props label: "I agree to the terms",
              name: "terms",
              required: true,
              errors: ["must be accepted"]

        slots description: "You can withdraw at any time."
        part :control
      end
    end

    conformance do
      behavior "a click sends change, and the caller's state stays" do
        story :default
        click part: :control
        emitted :change, value: true
        property part: :control, checked: false
      end

      behavior "a read-only box does not change" do
        story :checked
        click part: :control
        not_emitted :change
        attrs part: :control, aria_readonly: "true"
      end
    end
  end
end
