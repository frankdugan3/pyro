defmodule Pyro.Exemplars.FieldFrame do
  @moduledoc false
  # The frame of a `field` (`Pyro.Field`): the label, the help text and
  # the errors around a control, as `Pyro.Components.Field` draws them.
  use Pyro.Component, design: "../design.json"

  component :ex_field_frame do
    composite? true
    description "The frame of a control."
    guide "An exemplar of the frame that `field` puts around an input."

    prop :for, :string, required?: true, doc: "The control's id."
    prop :label, :string, required?: true, doc: "The label."
    prop :required, :boolean, default: false, doc: "Whether the label shows a mark."
    prop :hide_label, :boolean, default: false, doc: "Whether the label is hidden."
    prop :errors, {:list, :string}, default: [], doc: "The errors."
    prop :inline, :boolean, default: false, doc: "Whether the label follows the control."
    prop :group, :boolean, default: false, doc: "Whether the frame is a fieldset."
    slot :description, doc: "The help text."
    slot :inner_block, doc: "The control."

    helper :described_by do
      arg :id, :string
      arg :described, :boolean
      arg :errors, {:list, :string}
      arg :also, {:list, :string}
      returns {:optional, :string}
      doc "The `aria-describedby` of the control."

      examples [
        {["a", true, [], []], "a-description"},
        {["a", true, ["x"], []], "a-description a-error"},
        {["a", false, [], ["a-unit"]], "a-unit"}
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

    template ~PYRO"""
    <div data-inline={inline and ""} data-group={group and ""}>
      <label :part="label" id={for <> "-label"} for={for} :sr-only={hide_label}>
        {label}<span :if={required} :part="mark" aria-hidden="true">*</span>
      </label>
      <div :if={slotted?(:description)} :part="description" id={for <> "-description"}>
        <:slot name="description" />
      </div>
      <:slot />
      <div :if={not Enum.empty?(errors)} :part="errors" id={for <> "-error"}>
        <p :for={error <- errors} :part="error">{error}</p>
      </div>
    </div>
    """

    stories do
      story :default do
        props for: "email", label: "Email"
        slots inner_block: "Control"
        part :label
      end
    end
  end
end
