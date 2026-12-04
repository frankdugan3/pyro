defmodule Pyro.Components.Menu do
  @moduledoc "A button that opens a list of actions."
  use Pyro.Component, design: "design.json"

  component :menu do
    propagate [:color, :font_size]
    description "A button that opens a list of actions."

    guide """
    Set `label` to the text of the button (with `icon_only`, its
    accessible name: the button shows an icon, as in a row of a list), and
    put one menu item for each
    action in the menu, in order. The menu is a native popover: the button
    opens it, and Escape or a press outside closes it and gives the focus
    back to the button. Down or Up on the button opens it on the first or
    last item. In the menu, the arrow keys, Home and End move between the
    items, a typed letter finds an item by its label, and Tab closes it.
    Choosing an item sends `select` with its value; a link item follows its
    link. Use a menu for actions; use links for the pages of a site.
    """

    controller "menu.ts", emits: [:select]

    roving :items do
      on :menu
      items :focusable
      typeahead true
    end

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The text of the button that opens the menu."

    prop :icon, :icon, doc: "The name of an icon before the text of the button."

    prop :icon_only, :boolean,
      default: false,
      doc:
        "When true, the button shows only its icon (`more` without `icon`), and `label` is its accessible name and tooltip, as in the menu of a row."

    prop :size, {:enum, [:sm, :md]}, default: :md, doc: "The size of the button."

    slot :inner_block, required?: true, doc: "The menu items."

    event :select,
      detail: [id: :string],
      doc: "The user chose an item that is not a link. The detail holds its value as `id`."

    template ~PYRO"""
    <span>
      <Pyro.Components.IconButton
        :if={icon_only}
        :part="trigger"
        label={label}
        icon={icon || "more"}
        size={size}
        variant={:ghost}
        popovertarget={id_of(:menu)}
        aria-haspopup="menu"
        :keys="
          ArrowDown -> controller(:open_first)  # Open the menu on the first item
          ArrowUp   -> controller(:open_last)   # Open the menu on the last item
        "
      />
      <Pyro.Components.Button
        :else
        :part="trigger"
        label={label}
        icon={icon}
        size={size}
        variant={:outline}
        popovertarget={id_of(:menu)}
        aria-haspopup="menu"
        :keys="
          ArrowDown -> controller(:open_first)  # Open the menu on the first item
          ArrowUp   -> controller(:open_last)   # Open the menu on the last item
        "
      />
      <div
        :part="menu"
        id={id_of(:menu)}
        popover="auto"
        role="menu"
        aria-label={label}
        aria-orientation="vertical"
        :keys="Tab | Shift+Tab -> controller(:close) |> pass()  # Close the menu"
        :on-toggle={controller(:toggled)}
        :on-click={controller(:choose)}
      >
        <:slot />
      </div>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-block;
    }

    /* The menu sits under the button, its implicit anchor. */
    [part~="menu"] {
      inset: auto;
      position-area: block-end span-inline-end;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      min-inline-size: --size(menu);
      margin: --space(1) 0;
      padding: --space(1);
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      box-shadow: --shadow(floating);
    }
    """

    stories do
      story :default do
        props label: "Actions"
        handles [:select]

        slots inner_block: [
                {Pyro.Components.MenuItem, [value: "edit", icon: "edit"], [inner_block: "Edit"]},
                {Pyro.Components.MenuItem, [value: "duplicate"], [inner_block: "Duplicate"]},
                {Pyro.Components.MenuItem, [value: "archive", disabled: true],
                 [inner_block: "Archive"]},
                {Pyro.Components.MenuItem, [value: "delete", danger: true],
                 [inner_block: "Delete"]}
              ]

        part :trigger
        part :menu
      end

      story :icon_only do
        props label: "Actions for Tank 1", icon_only: true, size: :sm
        handles [:select]

        slots inner_block: [
                {Pyro.Components.MenuItem, [value: "edit", icon: "edit"], [inner_block: "Edit"]},
                {Pyro.Components.MenuItem, [value: "delete", danger: true],
                 [inner_block: "Delete"]}
              ]

        part :trigger
      end

      story :grouped do
        props label: "View"
        handles [:select]

        slots inner_block: [
                {Pyro.Components.MenuGroup, [label: "Sort by"],
                 [
                   inner_block: [
                     {Pyro.Components.MenuItem, [value: "name", kind: :radio, checked: true],
                      [inner_block: "Name"]},
                     {Pyro.Components.MenuItem, [value: "date", kind: :radio],
                      [inner_block: "Date"]}
                   ]
                 ]},
                {Pyro.Components.MenuSeparator, []},
                {Pyro.Components.MenuItem, [value: "archived", kind: :checkbox],
                 [inner_block: "Show archived"]},
                {Pyro.Components.MenuItem, [value: "export", icon: "download"],
                 [inner_block: "Export"]}
              ]
      end
    end

    conformance do
      behavior "the arrows pass over a separator and through groups" do
        story :grouped
        focus part: :trigger
        press "ArrowDown"
        focused text: "Name"
        attrs text: "Name", role: "menuitemradio", aria_checked: "true"
        press "ArrowDown"
        focused text: "Date"
        attrs text: "Date", aria_checked: "false"
        press "ArrowDown"
        focused text: "Show archived"
        attrs text: "Show archived", role: "menuitemcheckbox", aria_checked: "false"
        press "Enter"
        emitted :select, id: "archived"
      end

      behavior "Down on the button opens on the first item, and a letter finds an item" do
        story :default
        focus part: :trigger
        press "ArrowDown"
        focused text: "Edit"
        press "d"
        focused text: "Duplicate"
        press "Enter"
        emitted :select, id: "duplicate"
        focused part: :trigger
      end

      behavior "Up opens on the last item, the arrows wrap, and Escape returns the focus" do
        story :default
        focus part: :trigger
        press "ArrowUp"
        focused text: "Delete"
        press "ArrowDown"
        focused text: "Edit"
        open part: :menu
        press "Escape"
        focused part: :trigger
        closed part: :menu
      end

      behavior "an icon-only button is named by its label and opens the menu" do
        story :icon_only
        attrs part: :trigger, aria_label: "Actions for Tank 1"
        focus part: :trigger
        press "ArrowDown"
        focused text: "Edit"
        press "Enter"
        emitted :select, id: "edit"
      end

      behavior "a disabled item sends nothing" do
        story :default
        focus part: :trigger
        press "ArrowDown"
        click text: "Archive"
        not_emitted :select
        open text: "Archive"
      end
    end
  end
end
