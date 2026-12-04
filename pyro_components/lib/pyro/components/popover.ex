defmodule Pyro.Components.Popover do
  @moduledoc "A non-modal panel next to the button that opens it."
  use Pyro.Component, design: "design.json"

  component :popover do
    propagate [:color, :font_size]
    description "A non-modal panel next to the button that opens it."

    guide """
    Give the popover an `id`, and the button that opens it
    `popovertarget` with that id: the browser opens and closes it, with no
    script. Escape, a press outside and another popover close it, and the
    focus goes back to the button. The panel shows next to the button, on
    `side` (it flips when there is no room), aligned to its `align` edge.
    Always set `label`, because the panel is a dialog.

    To own the state, set `open`; the popover sends `close` when it closes
    for any reason, and the caller then sets `open` to false. A popover that
    the caller opens shows next to `anchor`, the id of an element, such as
    the filter chip that a filter editor edits. Use a dialog for a task
    that must end before the user goes on, and a menu for a list of
    actions.
    """

    controller "popover.ts", props: [:anchor]
    popover on: :root, open: :open, dismiss: :close

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the panel."

    prop :open, :boolean,
      doc:
        "Whether the panel shows. Without a value, the button and the browser open and close it."

    prop :anchor, :id,
      doc:
        "The id of the element that the panel shows next to. Without it, the button that opens it."

    prop :side, {:enum, [:bottom, :top, :start, :end]},
      default: :bottom,
      reflect?: true,
      doc: "The side of the button where the panel shows. It flips when there is no room."

    prop :align, {:enum, [:start, :center, :end]},
      default: :start,
      reflect?: true,
      doc: "The edge of the button that the panel lines up with."

    slot :inner_block, required?: true, doc: "The content of the panel."

    event :close, doc: "The panel closed. With `open`, set it to false."

    template ~PYRO"""
    <div popover="auto" role="dialog" aria-label={label}>
      <:slot />
    </div>
    """

    style ~CSS"""
    /* The browser places a popover in the middle; this one sits next to the
       button that opens it, its implicit anchor. */
    :host {
      inset: auto;
      position-area: block-end span-inline-end;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      inline-size: max-content;
      min-inline-size: --size(menu);
      max-inline-size: min(--size(popover), calc(100vw - --space(4)));
      max-block-size: calc(100vh - --space(8));
      margin: --space(1);
      padding: --space(3);
      overflow: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
    }

    :host([data-align="center"]) {
      position-area: block-end;
    }

    :host([data-align="end"]) {
      position-area: block-end span-inline-start;
    }

    :host([data-side="top"]) {
      position-area: block-start span-inline-end;
    }

    :host([data-side="top"][data-align="center"]) {
      position-area: block-start;
    }

    :host([data-side="top"][data-align="end"]) {
      position-area: block-start span-inline-start;
    }

    :host([data-side="start"]) {
      position-area: inline-start span-block-end;
    }

    :host([data-side="start"][data-align="center"]) {
      position-area: inline-start;
    }

    :host([data-side="start"][data-align="end"]) {
      position-area: inline-start span-block-start;
    }

    :host([data-side="end"]) {
      position-area: inline-end span-block-end;
    }

    :host([data-side="end"][data-align="center"]) {
      position-area: inline-end;
    }

    :host([data-side="end"][data-align="end"]) {
      position-area: inline-end span-block-start;
    }
    """

    stories do
      story :default do
        props label: "Filters"
        slots inner_block: "Only open batches"
        root tag: :div, attrs: [popover: "auto", role: "dialog", aria_label: "Filters"]
      end

      story :top_end do
        props label: "Filters", side: :top, align: :end
        slots inner_block: "Only open batches"
        root attrs: [data_side: "top", data_align: "end"]
      end

      # The caller owns `open`: the controller shows the panel, and Escape
      # sends `close`.
      story :open do
        props label: "Filters", open: true
        slots inner_block: "Only open batches"
        handles [:close]
      end

      story :anchored do
        props label: "Filters", open: true, anchor: "pyro-preview"
        slots inner_block: "Only open batches"
        handles [:close]
      end
    end

    conformance do
      # The preview's own container is the anchor.
      behavior "an anchored popover shows next to its anchor" do
        story :anchored
        open root: true
        attrs root: true, style: "position-anchor: --pyro-anchor-pyro-preview"
      end

      behavior "a controlled popover shows, and Escape sends close" do
        story :open
        focus root: true
        press "Escape"
        emitted :close
      end
    end
  end
end
