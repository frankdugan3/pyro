defmodule Pyro.Components.Toast do
  @moduledoc "One short message of a toaster."
  use Pyro.Component, design: "design.json"

  component :toast do
    composite? true
    propagate [:color, :font_size]
    concept_defaults variant: :neutral
    description "One short message of a toaster."

    guide """
    Put toasts in the default slot of a toaster, oldest first, one for each
    message. Set `value` to the id that the toaster's events send, and
    `message` to the text; `title`, `variant` and `action_label` are
    optional. Without a `duration`, a toast stays 4 to 10 seconds, by the
    length of its text, and at least 8 seconds with an action or for
    danger. The toaster runs the time and sends the events; a toast sends
    nothing itself. A danger toast is an alert, which assistive technology
    reads at once.
    """

    prop :value, :string,
      required?: true,
      doc: "The id of the toast, which the toaster's `dismiss` and `toast_action` send."

    prop :message, :string, text?: true, required?: true, doc: "The text of the toast."
    prop :title, :string, text?: true, doc: "A short title above the message."

    prop :action_label, :string,
      text?: true,
      doc: "The text of the action button, such as \"Undo\". Without it, there is no action."

    prop :duration, :integer,
      doc:
        "The time the toast shows, in milliseconds. Without it, the time comes from the length of the text."

    messages do
      message :dismiss, "Dismiss", doc: "The accessible name of the Dismiss button."
    end

    helper :shown_duration do
      arg :duration, {:optional, :integer}
      arg :text, :string
      arg :long, :boolean
      returns :integer

      doc "The time a toast shows: `duration` when it is set, else 4 s plus 40 ms per character, at most 10 s, and at least 8 s when `long` (an action, or danger)."

      examples [
        {[1500, "Saved.", false], 1500},
        {[nil, "Saved.", false], 4240},
        {[nil, "Saved.", true], 8000},
        {[nil, String.duplicate("a", 200), false], 10_000}
      ]

      body do
        if duration != nil and duration > 0,
          do: duration,
          else:
            if(long,
              do: max(min(10_000, 4000 + 40 * grapheme_count(text)), 8000),
              else: min(10_000, 4000 + 40 * grapheme_count(text))
            )
      end
    end

    template ~PYRO"""
    <li
      :concept={status(variant)}
      data-value={value}
      data-duration={Integer.to_string(
        shown_duration(duration, (title || "") <> message, action_label != nil or variant == :danger)
      )}
      style={"--_toast-duration: " <>
        Integer.to_string(
          shown_duration(
            duration,
            (title || "") <> message,
            action_label != nil or variant == :danger
          )
        ) <> "ms"}
    >
      <span :part="icon">
        <Pyro.Components.Icon name={variant_icon(:status, variant) || "info"} />
      </span>
      <div :part="body" role={variant == :danger and "alert"}>
        <span :if={variant_prefix(:status, variant) != ""} :sr-only :part="prefix">
          {variant_prefix(:status, variant) <> " "}
        </span>
        <p :if={title != nil} :part="heading">{title}</p>
        <p :part="message">{message}</p>
      </div>
      <Pyro.Components.Button
        :if={action_label != nil}
        :part="action"
        variant={:outline}
        size={:sm}
        label={action_label}
      />
      <Pyro.Components.IconButton :part="dismiss" icon="x" size={:sm} label={msg(:dismiss)} />
      <span :part="timer" aria-hidden="true"></span>
    </li>
    """

    style ~CSS"""
    /* `--_toast-duration` comes from the helper, in the root's style. */
    :host {
      --_toast-duration: 5000ms;
      position: relative;
      display: flex;
      gap: --space(3);
      align-items: flex-start;
      box-sizing: border-box;
      inline-size: 100%;
      padding: --space(3) --space(2) --space(3) --space(4);
      overflow: hidden;
      border-style: solid;
      border-width: --border-width(control);
      border-inline-start-width: calc(2 * --border-width(strong));
      border-radius: --radius(control);
      box-shadow: --shadow(floating);
      pointer-events: auto;
      animation: toast-in --duration(slow) --easing(standard);
    }

    /* The toaster hides a toast that a newer one pushed out. */
    :host(:is([data-pushed])) {
      display: none;
    }

    @keyframes toast-in {
      from {
        opacity: 0;
        translate: 0 --space(4);
      }
    }

    [part~="icon"] {
      display: inline-flex;
      padding-block-start: 1px;
      color: var(--_status-accent);
    }

    [part~="body"] {
      display: flex;
      flex: 1;
      flex-direction: column;
      gap: 1px;
      min-inline-size: 0;
    }

    [part~="heading"] {
      margin: 0;
      font-weight: --font-weight(strong);
    }

    [part~="message"] {
      margin: 0;
      overflow-wrap: anywhere;
    }

    [part~="action"] {
      flex: none;
      align-self: center;
    }

    [part~="dismiss"] {
      flex: none;
    }

    /* The time left: a thin bar that empties. It stops while the pointer is
       over the toast or the focus is in it, as the toaster's timer does. */
    [part~="timer"] {
      position: absolute;
      inset-block-end: 0;
      inset-inline: 0;
      block-size: 2px;
      background-color: var(--_status-accent);
      opacity: 0.5;
      animation: toast-timer var(--_toast-duration) linear forwards;
      transform-origin: left;
    }

    :host(:hover) [part~="timer"], :host(:focus-within) [part~="timer"] {
      animation-play-state: paused;
    }

    @keyframes toast-timer {
      to {
        scale: 0 1;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      :host {
        animation: none;
      }

      [part~="timer"] {
        display: none;
      }
    }
    """
  end
end
