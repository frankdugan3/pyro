defmodule Pyro.Components.MenuItem do
  @moduledoc "An item of a menu: an action, or a link."
  use Pyro.Component, design: "design.json"

  component :menu_item do
    propagate [:color, :cursor, :font, :font_size, :text_align, :white_space]
    description "An item of a menu: an action, or a link."

    guide """
    Put menu items in a menu, one for each action, in order. The content of
    an item is its label. Set `value` to the value that the menu's `select`
    sends, such as "edit". An item with `href` is a link; a disabled item is
    never a link and sends nothing, but the arrow keys still reach it.
    `danger` marks an action that deletes or cannot be undone. The menu
    moves the focus between its items, and a typed letter finds an item by
    its label.

    Set `kind` to checkbox for an option that turns on and off, or radio
    for one option of a group (put the group in a menu group), and
    `checked` to its state: the item shows a check mark, and choosing it
    sends `select` as an action does; the caller sets `checked`.

    A press on the item is its own `click` too, before the menu's
    `select`: a menu of actions, such as the menu of a table's row, can
    handle each item where it is declared. A disabled item gets the press
    too, so give its action to the items that are not disabled.
    """

    prop :value, :string,
      required?: true,
      doc: "The value that the menu sends in `select` when the user chooses the item."

    prop :icon, :icon, doc: "The name of an icon before the label."

    prop :danger, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the item is a destructive action and shows in the danger color."

    prop :disabled, :boolean,
      default: false,
      doc: "When true, the item shows, but the user cannot choose it."

    prop :href, :string,
      doc: "The link target. An item with an href that is not disabled is a link."

    prop :kind, {:enum, [:action, :checkbox, :radio]},
      default: :action,
      reflect?: true,
      doc:
        "An action, or a checkable item: `checkbox` turns an option on and off, `radio` picks one option of a group. A checkable item is never a link."

    prop :checked, :boolean,
      default: false,
      doc: "The state of a checkable item, as `aria-checked`. The caller sets it on `select`."

    slot :inner_block, required?: true, doc: "The label of the item."

    event :click,
      native: true,
      doc:
        "The user pressed the item; the menu's `select` follows. Run the item's own action here, and leave it off a disabled item, which gets the press too."

    fragment :content, ~PYRO"""
    <span :part="icon" aria-hidden="true">
      <Pyro.Components.Icon :if={kind != :action and checked} name="check" size={:sm} />
      <Pyro.Components.Icon :if={kind == :action and icon != nil} name={icon} size={:sm} />
    </span>
    <span :part="label"><:slot /></span>
    """

    navigation prop: :href

    template ~PYRO"""
    <a
      :if={href != nil and not disabled and kind == :action}
      role="menuitem"
      tabindex="-1"
      href={href}
      data-value={value}
    >
      <.content />
    </a>
    <button
      :else
      type="button"
      role={if kind == :checkbox,
        do: "menuitemcheckbox",
        else: if(kind == :radio, do: "menuitemradio", else: "menuitem")}
      tabindex="-1"
      data-value={value}
      aria-checked={if kind == :action, do: nil, else: if(checked, do: "true", else: "false")}
      aria-disabled={if disabled, do: "true", else: nil}
    >
      <.content />
    </button>
    """

    style ~CSS"""
    :host {
      display: flex;
      gap: --space(2);
      align-items: center;
      inline-size: 100%;
      min-block-size: --size(control);
      padding-inline: --space(2);
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast);
      font: inherit;
      text-align: start;
      text-decoration: none;
      cursor: pointer;
    }

    :host(:hover), :host(:focus-visible) {
      background-color: --color(neutral, hover);
    }

    :host(:focus-visible) {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    :host([data-danger]) {
      color: --color(danger, contrast);
    }

    :host(:is([aria-disabled="true"])) {
      color: --color(neutral, contrast_muted);
      cursor: default;
    }

    [part~="icon"] {
      display: inline-flex;
      inline-size: --size(icon_sm);
    }
    """
  end
end
