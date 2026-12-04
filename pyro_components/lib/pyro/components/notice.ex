defmodule Pyro.Components.Notice do
  @moduledoc "A banner in the colors of its status, with an icon, a title, actions and Dismiss."
  use Pyro.Component, design: "design.json"

  component :notice do
    propagate [:color, :cursor, :font_weight]
    concept_defaults variant: :info

    description "A banner in the colors of its status, with an icon, a title, actions and Dismiss."

    guide """
    Use a notice for a message about a page or a task that stays until the
    user acts, such as a restored draft or a failed sync. Set `variant` to
    info (the default), success, warning or danger. A danger notice is an
    alert. The icon and a hidden prefix, such as "Warning:", tell the state,
    so it is not given by the color only. Set `title` for a short title,
    put the text in the default slot and the buttons in the `actions` slot.
    When the parent handles `dismiss`, a Dismiss button shows and sends it;
    then remove the notice.
    """

    prop :title, :string, text?: true, doc: "A short title before the text."

    slot :inner_block, doc: "The text of the notice."
    slot :actions, doc: "The buttons of the notice."

    event :dismiss, on: {:click, :dismiss}, doc: "The user pressed Dismiss. Remove the notice."

    messages do
      message :dismiss, "Dismiss", doc: "The accessible name of the Dismiss button."
    end

    template ~PYRO"""
    <div :concept={status(variant)} role={variant == :danger and "alert"}>
      <span :part="icon">
        <Pyro.Components.Icon name={variant_icon(:status, variant) || "info"} />
      </span>
      <div :part="body">
        <span :if={variant_prefix(:status, variant) != ""} :sr-only :part="prefix">
          {variant_prefix(:status, variant) <> " "}
        </span>
        <p :if={title != nil} :part="heading">{title}</p>
        <div :if={slotted?(:inner_block)} :part="content"><:slot /></div>
        <div :if={slotted?(:actions)} :part="actions"><:slot name="actions" /></div>
      </div>
      <button
        :if={handled?(:dismiss)}
        :part="dismiss"
        :concept={control(:ghost, nil, :sm)}
        type="button"
        aria-label={msg(:dismiss)}
        title={msg(:dismiss)}
      >
        <Pyro.Components.Icon name="x" size={:sm} />
      </button>
    </div>
    """

    style ~CSS"""
    :host {
      display: flex;
      gap: --space(3);
      align-items: flex-start;
      padding: --space(3) --space(4);
      border-style: solid;
      border-width: --border-width(control);
      border-inline-start-width: calc(2 * --border-width(strong));
      border-radius: --radius(control);
      animation: notice-in --duration(base) --easing(standard);
    }

    @keyframes notice-in {
      from {
        opacity: 0;
        translate: 0 calc(-1 * --space(1));
      }
    }

    @media (prefers-reduced-motion: reduce) {
      :host {
        animation: none;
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
      gap: --space(1);
      min-inline-size: 0;
    }

    [part~="heading"] {
      margin: 0;
      font-weight: --font-weight(strong);
    }

    [part~="content"] {
      color: --color(neutral, contrast);
    }

    [part~="actions"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      margin-block-start: --space(2);
    }

    /* Dismiss is a ghost control in the colors of the status. */
    [part~="dismiss"] {
      --_control-contrast: var(--_status-contrast);
      --_control-hover: var(--_status-hover);
      --_control-active: var(--_status-active);
      --_control-padding-inline: 0;
      flex: none;
      inline-size: var(--_control-block-size);
      margin-block-start: calc(-1 * --space(1));
      margin-inline-end: calc(-1 * --space(2));
    }
    """

    stories do
      story :default do
        props title: "Draft restored"
        slots inner_block: "Your changes from yesterday are back."
        root tag: :div, attrs: [data_variant: "info"]
        no_attr :role
        no_part :dismiss
        text :heading, "Draft restored"
        text :prefix, "Note:"
      end

      story :warning do
        props variant: :warning, title: "Low stock"
        handles [:dismiss]
        slots inner_block: "Cascade hops run out in 3 days."
        part :dismiss
        text :prefix, "Warning:"
      end

      story :danger do
        props variant: :danger, title: "Sync failed"
        slots inner_block: "The last 2 readings were not saved."
        root attrs: [role: "alert"]
      end

      story :warning_german do
        locale "de"
        props variant: :warning, title: "Wenig Vorrat"
        handles [:dismiss]
        slots inner_block: "Der Cascade-Hopfen reicht noch 3 Tage."
        text :prefix, "Warnung:"
      end
    end

    conformance do
      expect "the actions show only when given" do
        slots inner_block: "Saved.", actions: "Undo"
        part :actions
      end

      expect "a notice with only a title has no content part" do
        given title: "Saved"
        no_part :content
        no_part :actions
      end
    end
  end
end
