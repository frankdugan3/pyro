defmodule Pyro.Components.Field do
  @moduledoc "The frame of one control: its label, help text and errors."
  use Pyro.Component, design: "design.json"

  component :field do
    composite? true
    propagate [:color, :font_size, :font_weight, :line_height, :text_align]
    description "The frame of one control: its label, help text and errors."

    guide """
    Every input renders a Field around its control, so the frame is the
    same everywhere. Set `for` to the control's id and `label` to its
    name. Help text goes in the `description` slot (id
    `<for>-description`) and the `errors` show under the control (id
    `<for>-error`). Give the control `aria-describedby` from
    `described_by/4`, and `aria-invalid` while there are errors. Its
    last argument lists the ids of other parts that describe the control,
    such as a unit. A
    `required` control shows a mark that assistive technology does not
    read: the control's own `required` says it. `inline` puts the label
    after the control, for a checkbox or a switch. `group` makes the
    frame a `<fieldset>` with a `<legend>`, for a group of controls; the
    fieldset itself is described by the help text and the errors, and
    `for` is the start of their ids.
    """

    prop :for, :string, required?: true, doc: "The id of the control that the label names."
    prop :label, :string, text?: true, required?: true, doc: "The label of the control."

    prop :required, :boolean,
      default: false,
      doc: "When true, the label shows a mark. Set `required` on the control too."

    prop :hide_label, :boolean,
      default: false,
      doc: "When true, the label is for assistive technology only."

    prop :errors, {:list, :string}, default: [], doc: "The errors, one line each."

    prop :inline, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the label follows the control on its line, as for a checkbox."

    prop :group, :boolean,
      default: false,
      doc: "When true, the frame is a `<fieldset>` and the label its `<legend>`."

    prop :describedby, :string,
      doc:
        "With `group`, more ids that describe the fieldset (space separated), such as an error that the caller shows."

    slot :description, doc: "Help text, such as the format of the value."
    slot :inner_block, doc: "The control."

    helper :described_by do
      arg :id, :string
      arg :described, :boolean
      arg :errors, {:list, :string}
      arg :also, {:list, :string}
      returns {:optional, :string}

      doc """
      The `aria-describedby` of a control: its description, its errors and
      the ids `also` of the parts that also describe it (a unit), or nil.
      """

      examples [
        {["email", false, [], []], nil},
        {["email", true, [], []], "email-description"},
        {["email", false, ["Required"], []], "email-error"},
        {["email", true, ["Required"], []], "email-description email-error"},
        {["volume", true, [], ["volume-suffix"]], "volume-description volume-suffix"},
        {["volume", false, [], ["volume-suffix"]], "volume-suffix"}
      ]

      body do
        if not described and Enum.empty?(errors) and Enum.empty?(also),
          do: nil,
          else:
            join(
              if(described, do: [id <> "-description"], else: []) ++
                if(Enum.empty?(errors), do: [], else: [id <> "-error"]) ++ also,
              " "
            )
      end
    end

    fragment :mark, ~PYRO"""
    <span :if={required} :part="required" aria-hidden="true">*</span>
    """

    fragment :description, ~PYRO"""
    <div :if={slotted?(:description)} :part="description" id={for <> "-description"}>
      <:slot name="description" />
    </div>
    """

    fragment :errors, ~PYRO"""
    <div :if={not Enum.empty?(errors)} :part="errors" id={for <> "-error"}>
      <p :for={error <- errors} :part="error">
        <Pyro.Components.Icon name="alert" size={:sm} />
        <span>{error}</span>
      </p>
    </div>
    """

    template ~PYRO"""
    <fieldset
      :if={group}
      aria-describedby={described_by(
        for,
        slotted?(:description),
        errors,
        if(describedby == nil, do: [], else: [describedby])
      )}
    >
      <legend :part="label" :sr-only={hide_label}>{label}<.mark /></legend>
      <.description />
      <:slot />
      <.errors />
    </fieldset>
    <div :else>
      <div :part="head">
        <label :part="label" id={for <> "-label"} for={for} :sr-only={hide_label}>{label}<.mark /></label>
        <.description />
      </div>
      <:slot />
      <.errors />
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-direction: column;
      gap: --space(1);
      min-inline-size: 0;
      margin: 0;
      padding: 0;
      border: 0;
    }

    /* A checkbox or a switch: the control, then its label and help text. */
    :host([data-inline]) {
      display: grid;
      grid-template-columns: auto minmax(0, 1fr);
      column-gap: --space(2);
      align-items: start;
    }

    :host([data-inline]) [part~="head"] {
      order: 1;
    }

    :host([data-inline]) [part~="errors"] {
      grid-column: 2;
      order: 2;
    }

    [part~="head"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
    }

    [part~="label"] {
      display: inline-flex;
      gap: --space(1);
      align-items: baseline;
      padding: 0;
      color: --color(neutral, contrast);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
      line-height: 1.25;
    }

    [part~="required"] {
      color: --color(danger, accent);
      font-weight: --font-weight(strong);
    }

    [part~="description"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      line-height: 1.5;
    }

    [part~="errors"] {
      display: flex;
      flex-direction: column;
      gap: --space(1);
    }

    [part~="error"] {
      display: flex;
      gap: --space(1);
      align-items: flex-start;
      margin: 0;
      color: --color(danger, contrast);
      font-size: --font-size(small);
      font-weight: --font-weight(medium);
      line-height: 1.5;
    }
    """

    stories do
      story :default do
        props for: "email", label: "Email", required: true
        slots inner_block: "Control", description: "We send the receipt here."
        part :label
        text :description, "We send the receipt here."
        no_part :errors
      end

      story :errors do
        props for: "email", label: "Email", errors: ["can't be blank", "is invalid"]
        slots inner_block: "Control"
        text :error, "can't be blank"
      end

      story :group do
        props for: "kind", label: "Kind", group: true
        slots inner_block: "Controls"
        root tag: :fieldset
      end
    end
  end
end
