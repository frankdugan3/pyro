defmodule Pyro.Components.Tooltip do
  @moduledoc "A short hint for a control, shown on hover and on focus."
  use Pyro.Component, design: "design.json"

  component :tooltip do
    composite? true
    propagate [:color, :cursor, :font]
    description "A short hint for a control, shown on hover and on focus."

    guide """
    Use a tooltip for a hint that is not worth a line of its own, such as
    what an abbreviation in a header means. The tooltip is its own trigger:
    a button with the default slot's content (an info icon without it),
    which `aria-describedby` ties to the hint. Give an icon trigger a
    `label`, its accessible name; an info icon is "More information" by
    default. A press on the trigger sends `press`, so a tooltip can be the
    button of an action too.

    The hint shows on hover, after a short delay, and on focus, and hides
    when the pointer or the focus leaves and on Escape. A browser with
    `interestfor` does it itself; elsewhere the hint is a popover that the
    controller shows. Keep it to a short phrase: it is plain text, with
    nothing to click.
    """

    # The controller's context gives `js`, which keeps the anchor styles
    # across a LiveView patch.
    controller "tooltip.ts"

    prop :text, :string, text?: true, required?: true, doc: "The hint, a short phrase."

    prop :label, :string,
      text?: true,
      doc: "The accessible name of the trigger, when its content is an icon."

    prop :placement, {:enum, [:top, :bottom, :start, :end]},
      default: :top,
      reflect?: true,
      doc: "The side of the trigger that the hint shows on, when it fits there."

    slot :inner_block, doc: "The trigger's content. Without it, an info icon."

    event :press, on: {:click, :trigger}, doc: "The user pressed the trigger."

    template ~PYRO"""
    <span>
      <button
        :part="trigger"
        type="button"
        aria-label={label || if(slotted?(:inner_block), do: nil, else: msg(:info))}
        aria-describedby={id_of(:tip)}
        :keys="Escape -> controller(:hide) |> pass()  # Hide the hint"
      >
        <:slot :if={slotted?(:inner_block)} />
        <Pyro.Components.Icon :else name="info" size={:sm} />
      </button>
      <span :part="tip" id={id_of(:tip)} popover="hint" role="tooltip">{text}</span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
      vertical-align: middle;
    }

    [part~="trigger"] {
      display: inline-flex;
      align-items: center;
      padding: 0;
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      cursor: help;

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: 2px;
      }
    }

    /* A popover in the top layer, next to its trigger (the controller
       anchors it). */
    [part~="tip"] {
      inset: auto;
      position-area: block-start;
      position-try-fallbacks: flip-block, flip-inline;
      max-inline-size: --size(track_phrase);
      margin: --space(1);
      padding: --space(1) --space(2);
      overflow: visible;
      border: 0;
      border-radius: --radius(small);
      background-color: --color(neutral, contrast);
      color: --color(neutral, surface);
      font-size: --font-size(caption);
      line-height: 1.3;
      text-align: start;
      pointer-events: none;
    }

    :host([data-placement="bottom"]) [part~="tip"] {
      position-area: block-end;
    }

    :host([data-placement="start"]) [part~="tip"] {
      position-area: inline-start;
    }

    :host([data-placement="end"]) [part~="tip"] {
      position-area: inline-end;
    }
    """

    messages do
      message :info, "More information", doc: "The accessible name of the info icon trigger."
    end

    stories do
      story :default do
        props text: "The original gravity, before the yeast.", label: "About OG"
        handles [:press]
        part :trigger
        part :tip
        text :tip, "The original gravity, before the yeast."
      end

      story :text_trigger do
        props text: "International Bitterness Units", placement: :bottom
        slots inner_block: "IBU"
        root attrs: [data_placement: "bottom"]
        text :trigger, "IBU"
      end

      story :german do
        locale "de"
        props text: "Die Stammwürze vor der Gärung."
        part :trigger
      end
    end

    conformance do
      behavior "a hover shows the hint after a delay" do
        story :default
        hover part: :trigger
        wait 900
        open part: :tip
      end

      behavior "the focus shows the hint, and Escape hides it" do
        story :default
        focus part: :trigger
        wait 900
        open part: :tip
        press "Escape"
        closed part: :tip
      end

      behavior "a press on the trigger sends press" do
        story :default
        click part: :trigger
        emitted :press
      end
    end
  end
end
