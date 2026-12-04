defmodule Pyro.Components.Steps do
  @moduledoc "The steps of a form, or the states of a workflow, in order."
  use Pyro.Component, design: "design.json"

  component :steps do
    propagate [
      :color,
      :cursor,
      :font,
      :font_size,
      :font_weight,
      :list_style,
      :text_align,
      :white_space
    ]

    description "The steps of a form, or the states of a workflow, in order."

    guide """
    Set `label` to the name of the list, such as "Order progress", and put
    one step for each step in it, in order, with its label as its content.
    Each step has a value and a status: complete, current, upcoming, error
    or skipped. Each status has its own icon and its own text, so the color
    is not the only sign. The current step has `aria-current`. When the
    caller handles `select`, a complete step is a button that sends it with
    the step's value, to go back to it. With `orientation` vertical, the
    steps go from top to bottom.

    The steps of a form are controlled: set `value` to the value of the
    current step (the step that is the value is current, whatever its
    status; a step without a status is otherwise upcoming), update it on
    `select`, and put the content of
    the current step, such as its inputs, in the `panel` slot, which shows
    under the steps as a group named by the current step.
    """

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the steps."

    prop :orientation, {:enum, [:horizontal, :vertical]},
      default: :horizontal,
      reflect?: true,
      doc: "The axis of the steps."

    prop :value, :string,
      doc:
        "The value of the current step, for steps that the caller controls (the steps of a form)."

    prop :panel_label, :string,
      text?: true,
      doc: "The accessible name of the panel: the label of the current step."

    slot :panel, doc: "The content of the current step, under the steps."

    event :select,
      detail: [id: :string],
      doc:
        "The user chose a complete step. The detail holds its value as `id`; the caller sets `value` to it."

    family do
      member Pyro.Components.Step, as: :step
      provide :selectable, handled?(:select)
      provide :current, value
    end

    template ~PYRO"""
    <div>
      <nav :part="nav" aria-label={label}>
        <ol :part="list"><:slot name="step" /></ol>
      </nav>
      <div :if={slotted?(:panel)} :part="panel" role="group" aria-label={panel_label}>
        <:slot name="panel" />
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      display: block;
    }

    [part~="panel"] {
      display: grid;
      gap: --space(4);
      padding-block-start: --space(6);
    }

    [part~="list"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      margin: 0;
      padding: 0;
      list-style: none;
      counter-reset: step;
    }

    :host([data-orientation="vertical"]) [part~="list"] {
      flex-direction: column;
      gap: --space(2);
      align-items: stretch;
    }
    """

    stories do
      story :default do
        props label: "Order progress"

        slots step: [
                {Pyro.Components.Step, [value: "details", status: :complete],
                 [inner_block: "Details"]},
                {Pyro.Components.Step, [value: "items", status: :current],
                 [inner_block: "Items"]},
                {Pyro.Components.Step, [value: "review"], [inner_block: "Review"]}
              ]

        part :nav
        part :list
        renders Pyro.Components.Step
      end

      story :vertical do
        props label: "Batch workflow", orientation: :vertical
        handles [:select]

        slots step: [
                {Pyro.Components.Step, [value: "brew", status: :complete], [inner_block: "Brew"]},
                {Pyro.Components.Step, [value: "ferment", status: :error],
                 [inner_block: "Ferment"]},
                {Pyro.Components.Step, [value: "condition", status: :skipped],
                 [inner_block: "Condition"]},
                {Pyro.Components.Step, [value: "package"], [inner_block: "Package"]}
              ]

        root attrs: [data_orientation: "vertical"]
      end

      story :described do
        props label: "New batch", orientation: :vertical

        slots step: [
                {Pyro.Components.Step,
                 [value: "recipe", status: :complete, description: "West Coast IPA"],
                 [inner_block: "Recipe"]},
                {Pyro.Components.Step,
                 [value: "tank", status: :current, description: "A free tank for 14 days"],
                 [inner_block: "Tank"]},
                {Pyro.Components.Step, [value: "notes", optional: true], [inner_block: "Notes"]}
              ]

        renders Pyro.Components.Step
      end

      story :form do
        props label: "New recipe", value: "targets", panel_label: "The targets"
        handles select: {:value, :id}

        slots step: [
                {Pyro.Components.Step, [value: "basics", status: :complete],
                 [inner_block: "The beer"]},
                {Pyro.Components.Step, [value: "targets"], [inner_block: "The targets"]},
                {Pyro.Components.Step, [value: "review"], [inner_block: "Review"]}
              ],
              panel: "The gravities, the bitterness and the color."

        part :panel
        renders Pyro.Components.Step
      end
    end

    conformance do
      behavior "the value is the current step, and its panel shows" do
        story :form
        attrs step: "targets", aria_current: "step"
        visible text: "The gravities, the bitterness and the color."
      end

      behavior "a complete step selects, and the value follows" do
        story :form
        click step: "basics"
        emitted :select, id: "basics"
        attrs step: "basics", aria_current: "step"
      end

      behavior "a complete step selects" do
        story :vertical
        click step: "brew"
        emitted :select, id: "brew"
      end

      behavior "a step shows its description, and an optional step says so" do
        story :described
        visible text: "A free tank for 14 days"
        visible text: "Optional"
        attrs step: "notes", data_optional: true
      end
    end
  end
end
