defmodule Pyro.Components.IconButton do
  @moduledoc "A button that shows only an icon, with its name as the tooltip."
  use Pyro.Component, design: "design.json"

  component :icon_button do
    propagate [:color, :cursor]
    concept_defaults variant: :ghost
    description "A button that shows only an icon, with its name as the tooltip."

    guide """
    Use an icon button for a well-known action in a tight place, such as
    Close, Remove or Next. Set `icon` and `label`: the label is the
    accessible name and the tooltip. The default variant is `ghost`. Set
    `busy` while the action runs: a spinner replaces the icon. Set
    `pressed` for a toggle button, and `expanded` with `controls` for a
    button that shows and hides other content. Use a button with text when
    the icon alone does not say what the action does.

    `extra_icon` shows a second icon after the first, such as the file type
    of a download (Export CSV: `download` with `file-csv`). With
    `tip`, the label shows in a styled tip under the button on hover and
    on keyboard focus, with `shortcut` after it, instead of the browser's
    `title`.
    """

    prop :icon, :icon, required?: true, doc: "The name of the icon."

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the button, and its tooltip."

    prop :size, {:enum, [:sm, :md]},
      default: :md,
      reflect?: true,
      doc: "The size of the button. Use `sm` in dense rows, such as a table or a toolbar."

    prop :disabled, :boolean,
      default: false,
      doc: "When true, the button does not respond to input."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the action runs: a spinner replaces the icon, and the button is disabled."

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

    prop :tooltip, :string,
      text?: true,
      doc: "The tooltip, as the `title` attribute, when it differs from `label`."

    prop :popovertarget, :id, doc: "The id of the popover that the button opens."

    prop :extra_icon, :icon,
      reflect?: true,
      doc:
        "A second icon after `icon`, such as the file type of a download (`download` with `file-csv`). The button grows to hold both."

    prop :shortcut, :string,
      doc:
        "A keyboard shortcut that the tip shows after the label, such as \"E\". It does not bind the keys (`:shortcut` binds them and sets it)."

    prop :tip, :boolean,
      default: false,
      reflect?: true,
      doc:
        "When true, the label (and `shortcut`) shows in a styled tip under the button on hover and on focus, instead of the `title` tooltip."

    event :click, native: true, doc: "The user pressed the button."

    template ~PYRO"""
    <button
      :concept={control(variant, intent, size)}
      type={type}
      disabled={disabled or busy}
      popovertarget={popovertarget}
      aria-label={label}
      title={if tip, do: nil, else: tooltip || label}
      aria-busy={busy}
      aria-pressed={pressed}
      aria-expanded={expanded}
      aria-controls={controls}
    >
      <Pyro.Components.Spinner :if={busy} :part="spinner" size={size} />
      <Pyro.Components.Icon :else :part="icon" name={icon} size={size} />
      <Pyro.Components.Icon
        :if={extra_icon != nil and not busy}
        :part="extra_icon"
        name={extra_icon}
        size={size}
      />
      <span :if={tip} :part="tip" aria-hidden="true">
        <span :part="tip_label">{tooltip || label}</span>
        <kbd :if={shortcut != nil} :part="shortcut">{shortcut}</kbd>
      </span>
    </button>
    """

    style ~CSS"""
    /* The concept gives the block size; the button is as wide as it is tall. */
    :host {
      --_control-padding-inline: 0;
      position: relative;
      aspect-ratio: 1;
    }

    /* Two icons: the button is as wide as they need. */
    :host([data-extra-icon]) {
      --_control-padding-inline: --space(2);
      aspect-ratio: auto;
    }

    /* The tip: under the button, on hover and on keyboard focus. */
    [part~="tip"] {
      position: absolute;
      inset-block-start: calc(100% + --space(1));
      inset-inline-start: 50%;
      z-index: 10;
      display: none;
      gap: --space(2);
      align-items: center;
      padding: --space(1) --space(2);
      border-radius: --radius(small);
      background-color: --color(neutral, contrast);
      color: --color(neutral, surface);
      box-shadow: --shadow(floating);
      font-size: --font-size(caption);
      font-weight: --font-weight(medium);
      line-height: 1.3;
      white-space: nowrap;
      pointer-events: none;
      transform: translateX(-50%);
    }

    :host(:hover) [part~="tip"], :host(:focus-visible) [part~="tip"] {
      display: inline-flex;
    }

    [part~="shortcut"] {
      padding-inline: --space(1);
      border: solid --border-width(control) currentColor;
      border-radius: --radius(small);
      opacity: 0.8;
      font-family: inherit;
      font-size: --font-size(caption);
    }
    """

    stories do
      story :default do
        props icon: "edit", label: "Edit"

        root tag: :button, attrs: [type: "button", aria_label: "Edit", title: "Edit"]

        part :icon
        no_part :spinner
      end

      story :small do
        props icon: "x", label: "Remove", size: :sm
        root attrs: [data_size: "sm"]
      end

      story :outline do
        props icon: "filter", label: "Filter", variant: :outline
        root attrs: [data_variant: "outline"]
      end

      story :busy do
        props icon: "check", label: "Saving", busy: true, intent: :confirm
        root attrs: [disabled: true, aria_busy: "true"]
        part :spinner
        no_part :icon
      end

      story :pressed do
        props icon: "star", label: "Favorite", pressed: true, variant: :outline
        root attrs: [aria_pressed: "true"]
      end

      story :export do
        props icon: "download",
              extra_icon: "file-csv",
              label: "Export CSV",
              shortcut: "E",
              tip: true,
              variant: :outline

        root attrs: [aria_label: "Export CSV", data_tip: true, data_extra_icon: "file-csv"]
        no_attr :title
        part :extra_icon
        part :tip
        text :tip_label, "Export CSV"
        text :shortcut, "E"
      end

      matrix variant: [:variant, :intent], theme: [:light, :dark]
    end

    conformance do
      expect "the default variant is ghost" do
        given icon: "edit", label: "Edit"
        root attrs: [data_variant: "ghost", data_intent: "neutral"]
      end

      expect "a tooltip that differs from the label" do
        given icon: "x", label: "Remove", tooltip: "Remove the filter"
        root attrs: [aria_label: "Remove", title: "Remove the filter"]
      end

      expect "without tip, the label is the title and there is no tip" do
        given icon: "download", label: "Export Excel", extra_icon: "file-spreadsheet"
        root attrs: [title: "Export Excel"]
        part :extra_icon
        no_part :tip
      end

      behavior "the tip shows on hover" do
        story :export
        not_visible part: :tip
        hover root: true
        visible part: :tip
      end

      expect "a plain icon button has no toggle state" do
        given icon: "edit", label: "Edit"
        no_attr :aria_pressed
        no_attr :aria_expanded
        no_attr :aria_busy
      end
    end
  end
end
