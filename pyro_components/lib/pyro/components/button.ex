defmodule Pyro.Components.Button do
  @moduledoc "A button that starts an action."
  use Pyro.Component, design: "design.json"

  component :button do
    propagate [:cursor, :font_size]
    description "A button that starts an action."

    guide """
    Use `variant` to set the importance and `intent` to set the meaning.
    Use one `solid` button with the `confirm` intent for each region.

    Set `label` to the text, or put the text in the default slot, which
    wins over `label`. Set `icon` to show an icon before the text; the
    `leading` slot replaces it. For a button with only an icon, use an icon
    button, and for a link that looks like a button, a link button. Set
    `busy` while the action runs: the button shows a spinner and does not
    take input. Set `pressed` for a toggle button, and `expanded` with
    `controls` for a button that shows and hides other content.

    `shortcut` only shows the keys, in a key cap that assistive technology
    does not read. Give the keys to assistive technology with
    `aria-keyshortcuts`, in its own form (`Control+K`), which the button
    puts on its root. The `:shortcut` directive (`:shortcut="search: Mod+K"`)
    sets both, and binds the keys.
    """

    prop :label, :string,
      text?: true,
      doc: "The text of the button, when the default slot is empty."

    prop :size, {:enum, [:sm, :md]},
      default: :md,
      reflect?: true,
      doc: "The size of the button. Use `sm` in dense rows, such as a table or a toolbar."

    prop :icon, :icon, doc: "The name of an icon before the text. The `leading` slot replaces it."

    prop :disabled, :boolean,
      default: false,
      doc: "When true, the button does not respond to input."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc:
        "When true, the action runs: the button shows a spinner, is disabled and has `aria-busy`."

    prop :type, {:enum, [:button, :submit, :reset]},
      default: :button,
      doc: "The form behavior of the button."

    prop :pressed, :boolean,
      doc:
        "The state of a toggle button, as `aria-pressed`. Without a value, the button is not a toggle button."

    prop :expanded, :boolean,
      doc:
        "Whether the content that the button controls is shown, as `aria-expanded`. Without a value, the button has no `aria-expanded`."

    prop :controls, :id,
      doc: "The id of the content that the button shows or changes, as `aria-controls`."

    prop :shortcut, :string,
      doc:
        "A keyboard shortcut to show after the text, such as \"⌘K\", hidden from assistive technology. It does not bind the keys: `aria-keyshortcuts` names them."

    prop :tooltip, :string, text?: true, doc: "The tooltip, as the `title` attribute."
    prop :popovertarget, :id, doc: "The id of the popover that the button opens."

    slot :leading, doc: "Content before the text, such as a custom icon. It replaces `icon`."
    slot :inner_block, doc: "The text of the button. It wins over `label`."

    event :click, native: true, doc: "The user pressed the button."

    custom_property :control_block_size, :length do
      description "Minimum block size of the button."
      guide "Raise it for touch-first layouts. Keep it equal across controls in one row."
      themeable? true
    end

    navigation event: :click

    template ~PYRO"""
    <button
      :concept={control(variant, intent, size)}
      type={type}
      disabled={disabled or busy}
      popovertarget={popovertarget}
      title={tooltip}
      aria-busy={busy}
      aria-pressed={pressed}
      aria-expanded={expanded}
      aria-controls={controls}
    >
      <Pyro.Components.Spinner :if={busy} :part="spinner" size={size} />
      <span :if={not busy and (icon != nil or slotted?(:leading))} :part="icon">
        <:slot name="leading"><Pyro.Components.Icon name={icon} size={size} /></:slot>
      </span>
      <span :if={slotted?(:inner_block) or label != nil} :part="label"><:slot />{if slotted?(
                                                                                      :inner_block
                                                                                    ),
                                                                                    do: nil,
                                                                                    else: label}</span>
      <kbd :if={shortcut != nil} :part="shortcut" aria-hidden="true">{shortcut}</kbd>
    </button>
    """

    style ~CSS"""
    /* The concept sets the size; a themed block size replaces the md one. */
    :host {
      --_control-block-size: --default(control-block-size, --size(control));
      position: relative;
    }

    [part~="icon"] {
      display: inline-flex;
    }

    [part~="shortcut"] {
      padding-inline: --space(1);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(small);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-family: inherit;
      font-size: --font-size(caption);
    }
    """

    stories do
      story :default do
        slots inner_block: "Save"
        root tag: :button, attrs: [type: "button"]
        text :label, "Save"
      end

      story :with_icon do
        props icon: "plus", label: "Add batch"
        part :icon
        renders Pyro.Components.Icon
      end

      story :small do
        props size: :sm, label: "Filter", icon: "filter", variant: :outline
        root attrs: [data_size: "sm", data_variant: "outline"]
      end

      story :busy do
        props busy: true, label: "Saving", intent: :confirm
        root attrs: [disabled: true, aria_busy: "true"]
        part :spinner
        no_part :icon
      end

      story :pressed do
        props pressed: true, label: "Bold", variant: :outline
        root attrs: [aria_pressed: "true"]
      end

      story :shortcut do
        props label: "Search", shortcut: "⌘K", variant: :outline
        text :shortcut, "⌘K"
      end

      matrix variant: [:variant, :intent], theme: [:light, :dark]
    end

    conformance do
      expect "a toggle button that is off has aria-pressed false" do
        given pressed: false, label: "Bold"
        root attrs: [aria_pressed: "false"]
      end

      expect "a plain button has no toggle state" do
        given label: "Save"
        no_attr :aria_pressed
        no_attr :aria_expanded
        no_attr :aria_busy
      end

      expect "the leading slot replaces the icon" do
        given icon: "plus", label: "Add"
        slots leading: "★"
        text :icon, "★"
        no_component Pyro.Components.Icon
      end

      expect "the default slot wins over label" do
        given label: "Save"
        slots inner_block: "Store"
        text :label, "Store"
      end

      expect "an icon-only button has no label part" do
        given icon: "plus", tooltip: "Add"
        no_part :label
      end

      expect "a disabled button is disabled and has no spinner" do
        given disabled: true, label: "Save"
        root attrs: [disabled: true]
        no_part :spinner
      end
    end
  end
end
