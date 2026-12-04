defmodule Pyro.Components.Toaster do
  @moduledoc "Short messages at the edge of the screen that go away by themselves."
  use Pyro.Component, design: "design.json"

  component :toaster do
    composite? true
    propagate [:color, :font_size, :list_style]
    description "Short messages at the edge of the screen that go away by themselves."

    guide """
    Render one toaster in the application and put the toasts in its
    default slot: one toast for each message, oldest first. When the time
    of a toast runs out or the user presses its Dismiss button, the toaster
    sends `dismiss` with the toast's value; then remove the toast. The
    action of a toast sends `toast_action`, then `dismiss`. The time stops
    while the pointer is over a toast or the focus is in it. At most `max`
    toasts show: a new toast pushes out the oldest, and the toaster sends
    `dismiss` for it.

    The toaster is a log: assistive technology reads each new toast
    politely, and a danger toast at once.
    """

    controller "toaster.ts", props: [:max], emits: [:dismiss, :toast_action]

    prop :max, :integer,
      default: 4,
      doc: "The most toasts that show. A new toast pushes out the oldest, which gets `dismiss`."

    slot :inner_block, doc: "The toasts, oldest first."

    event :dismiss,
      detail: [id: :string],
      doc:
        "The time of a toast ran out, the user dismissed it, or a newer toast pushed it out. Remove the toast with this value."

    event :toast_action,
      detail: [id: :string],
      doc: "The user pressed the action of the toast with this value. A `dismiss` follows."

    messages do
      message :notifications, "Notifications", doc: "The accessible name of the list of toasts."
    end

    template ~PYRO"""
    <section
      role="log"
      aria-live="polite"
      aria-label={msg(:notifications)}
      :on-click={controller(:choose)}
      :on-mouseover={controller(:enter)}
      :on-mouseout={controller(:leave)}
      :on-focusin={controller(:focused)}
      :on-focusout={controller(:blurred)}
    >
      <ol :part="list"><:slot /></ol>
    </section>
    """

    style ~CSS"""
    /* The toasts stack at the bottom of the screen, on the end side, clear
       of a phone's notch and home bar (the safe area). */
    :host {
      position: fixed;
      inset-block-end: calc(--space(4) + env(safe-area-inset-bottom, 0px));
      inset-inline-end: calc(--space(4) + max(env(safe-area-inset-left, 0px), env(safe-area-inset-right, 0px)));
      z-index: --z(popover);
      inline-size: min(24rem, calc(100vw - 2 * --space(4) - env(safe-area-inset-left, 0px) - env(safe-area-inset-right, 0px)));
      pointer-events: none;
    }

    [part~="list"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      margin: 0;
      padding: 0;
      list-style: none;
    }
    """

    stories do
      story :default do
        handles [:dismiss, :toast_action]

        slots inner_block: [
                {Pyro.Components.Toast,
                 [value: "saved", message: "Batch B-2026-043 saved.", variant: :success], []},
                {Pyro.Components.Toast,
                 [
                   value: "archived",
                   title: "Batch archived",
                   message: "B-2026-041 moved to the archive.",
                   action_label: "Undo"
                 ], []}
              ]

        part :list
      end

      story :short do
        handles [:dismiss]

        slots inner_block: [
                {Pyro.Components.Toast, [value: "short", message: "Copied.", duration: 600], []}
              ]
      end

      story :held do
        handles [:dismiss]

        slots inner_block: [
                {Pyro.Components.Toast, [value: "held", message: "Copied.", duration: 1500], []}
              ]
      end

      story :german do
        locale "de"

        slots inner_block: [
                {Pyro.Components.Toast,
                 [
                   value: "failed",
                   message: "Die Charge wurde nicht gespeichert.",
                   variant: :danger
                 ], []}
              ]

        part :list
      end
    end

    conformance do
      behavior "a short toast sends dismiss when its time runs out" do
        story :short
        emitted :dismiss, id: "short"
      end

      behavior "the action sends toast_action, then dismiss" do
        story :default
        click text: "Undo"
        emitted :toast_action, id: "archived"
        emitted :dismiss, id: "archived"
      end

      behavior "a hovered toast does not time out" do
        story :held
        hover in: {Pyro.Components.Toast, "held"}
        wait 2000
        not_emitted :dismiss
      end

      behavior "the Dismiss button sends dismiss" do
        story :default
        click part: :dismiss, in: {Pyro.Components.Toast, "saved"}
        emitted :dismiss, id: "saved"
      end
    end
  end
end
