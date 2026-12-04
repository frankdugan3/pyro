defmodule Pyro.Components.Toolbar do
  @moduledoc "A labelled group of controls. The arrow keys move between them."
  use Pyro.Component, design: "design.json"

  component :toolbar do
    description "A labelled group of controls. The arrow keys move between them."

    guide """
    Put buttons, menus and links in the default slot, and set `label` to the
    name of the group, such as "Batch actions". Left and Right move the
    focus between the controls (Up and Down in a `vertical` toolbar), and
    Home and End go to the first and the last. A text field keeps its own
    Left and Right. Every control stays in the Tab order.
    """

    roving :tools do
      items :focusable
    end

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the toolbar."

    prop :orientation, {:enum, [:horizontal, :vertical]},
      default: :horizontal,
      reflect?: true,
      doc: "The direction of the controls and of the arrow keys that move between them."

    slot :inner_block, required?: true, doc: "The controls of the toolbar."

    template ~PYRO"""
    <div role="toolbar" aria-label={label} aria-orientation={orientation}>
      <:slot />
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
    }

    :host([data-orientation="vertical"]) {
      flex-direction: column;
      align-items: stretch;
    }
    """

    stories do
      story :default do
        props label: "Batch actions"

        slots inner_block: [
                {Pyro.Components.Button, label: "Edit", variant: :outline},
                {Pyro.Components.Button, label: "Copy", variant: :outline},
                {Pyro.Components.Button, label: "Delete", variant: :outline}
              ]

        root tag: :div,
             attrs: [role: "toolbar", aria_label: "Batch actions", aria_orientation: "horizontal"]
      end

      story :vertical do
        props label: "Tools", orientation: :vertical

        slots inner_block: [
                {Pyro.Components.Button, label: "Edit", variant: :ghost},
                {Pyro.Components.Button, label: "Copy", variant: :ghost}
              ]

        root attrs: [aria_orientation: "vertical"]
      end
    end

    conformance do
      behavior "the arrows, Home and End move the focus among the controls" do
        story :default
        focus text: "Edit"
        press "ArrowRight"
        focused text: "Copy"
        press "End"
        focused text: "Delete"
        press "ArrowRight"
        focused text: "Edit"
        press "ArrowLeft"
        focused text: "Delete"
        press "Home"
        focused text: "Edit"
      end

      behavior "a vertical toolbar moves with Up and Down" do
        story :vertical
        focus text: "Edit"
        press "ArrowDown"
        focused text: "Copy"
        press "ArrowUp"
        focused text: "Edit"
      end
    end
  end
end
