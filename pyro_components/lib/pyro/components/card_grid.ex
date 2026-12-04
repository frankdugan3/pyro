defmodule Pyro.Components.CardGrid do
  @moduledoc "A grid of cards, one for each record, with a selection, a reorder and a menu."
  use Pyro.Component, design: "design.json"

  @entry {:map,
          [
            id: :string,
            label: :string,
            icon: {:optional, :icon},
            danger: {:optional, :boolean},
            disabled: {:optional, :boolean},
            href: {:optional, :string}
          ]}

  @fields [
    id: :string,
    label: :string,
    selected: {:optional, :boolean},
    select_label: {:optional, :string},
    handle_label: {:optional, :string},
    menu: {:optional, {:list, @entry}}
  ]

  @item {:map, @fields, open: true}

  component :card_grid do
    propagate [
      :color,
      :font,
      :font_family,
      :font_size,
      :font_weight,
      :line_height,
      :text_align,
      :white_space,
      :cursor
    ]

    description "A grid of cards, one for each record, with a selection, a reorder and a menu."

    guide """
    Use a card grid for records that read best as a summary, such as the
    recipes of a brewery. The columns fit the width, one on a phone. Each
    item of `items` has an id and a label, and may be selected and have the
    label of its checkbox, the label of its drag handle and a menu. The
    label is the title of the card (a heading one level below `level`, the
    grid's hidden heading: 3 by default), the `card` slot
    renders its body and the `meta` slot a decoration in its head; both get
    the item whole (with fields of the caller's own).

    When someone handles `activate`, the whole card opens the item: a
    click or Enter on the title sends `activate`. A click on a link, a
    button or an input inside the card does not open it. The arrow keys move
    between the titles (Up and Down by a row of the grid), Home and End go
    to the first and the last card; the grid has one tab stop.

    When someone handles `selection_toggle`, each card has a checkbox that
    sends it; when someone handles `selection_toggle_all`, the bar above the
    grid has a header checkbox that sends it. When someone handles `move`,
    each card has a drag handle: a drag or the keyboard (Space or Enter
    picks up, the arrow keys move, Space or Enter drops, Escape cancels)
    sends `move`. The caller moves the card; until its items come back, the
    card is marked pending. List is the same collection as lines.
    """

    controller "collection.ts", emits: [:move]

    roving :cards do
      on :items
      items [:open, :title_text]
      tab_stop true
      layout :grid
      activate :activate
    end

    reorder :cards do
      items :card
      handle :handle
      axis :x
      status :status
      emit :move
    end

    motion :cards do
      items :card
      lift :raise
      slide
    end

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the grid, also its hidden heading of level `level`."

    prop :level, :integer,
      default: 2,
      doc:
        "The heading level of the grid's hidden heading: 2, 3 or 4 (any other is 2). The titles of the cards are one level lower. The caller sets it from where the grid sits in the page's outline."

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of a heading for a level: h3, h4, h5, else h2."
      examples [{[2], "h2"}, {[3], "h3"}, {[5], "h5"}, {[1], "h2"}]

      body do
        if level == 3,
          do: "h3",
          else: if(level == 4, do: "h4", else: if(level == 5, do: "h5", else: "h2"))
      end
    end

    collection :items do
      doc "The items, in order. The slots get each item."
      shape @fields
      item_slot :card
      item_doc "The body of a card. It gets the item."
    end

    prop :all_selected, :boolean,
      default: false,
      doc: "The checked state of the header checkbox: every item on the page is selected."

    prop :some_selected, :boolean,
      default: false,
      doc: "The mixed state of the header checkbox: some items are selected, not all."

    prop :selected_count, :integer,
      doc:
        "The number of selected items, which the bar shows. Without it, the bar shows Select all."

    prop :more_matching, :boolean,
      default: false,
      doc:
        "More records match than the page shows: once every item is selected, the bar offers to select all matching ones (`select_all_matching`)."

    prop :matching_count, :integer,
      doc: "The number of records that match, on every page, which the offer names."

    prop :all_matching, :boolean,
      default: false,
      doc: "The caller selected every matching record, not only the page's: the bar says so."

    prop :reorder_enabled, :boolean,
      default: true,
      doc: "When false, the handles are disabled and a note tells why."

    prop :reorder_reason, :string, text?: true, doc: "Why the handles are disabled."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the items refresh. The items stay."

    slot :meta, arg: @item, doc: "The decoration in the head of a card, such as avatars."

    event :activate, detail: [id: :string], doc: "The user opened an item."

    event :selection_toggle,
      detail: [id: :string],
      doc: "The user checked or unchecked the checkbox of an item."

    event :selection_toggle_all, doc: "The user checked or unchecked the header checkbox."

    event :select_all_matching,
      doc:
        "The user chose to select every matching record, not only the page's. The caller selects them and sets `all_matching`."

    event :move,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :last]}
      ],
      doc: "The user moved an item `before` or `after` the target item, or to the end (`last`)."

    event :reorder_enable,
      doc: "The user pressed the button of the note that turns the reorder on."

    event :item_select,
      detail: [id: :string, item: :string],
      doc: "The user chose an entry of an item's menu: `id` is the item, `item` the entry."

    announce :status

    template ~PYRO"""
    <div data-layout="grid">
      <div
        :if={handled?(:selection_toggle_all) or (handled?(:move) and not reorder_enabled)}
        :part="bar"
      >
        <label :if={handled?(:selection_toggle_all)} :part="select_all">
          <input
            :part="select_all_box"
            type="checkbox"
            aria-label={msg(:select_all)}
            checked={all_selected}
            indeterminate={some_selected and not all_selected}
            :on-click={emit(:selection_toggle_all)}
          />
          <span aria-hidden="true">
            {if selected_count != nil and selected_count > 0,
              do: msg(:selected, count: selected_count),
              else: msg(:select_all)}
          </span>
        </label>
        <span :if={handled?(:selection_toggle_all) and all_matching} :part="matching">
          {if matching_count != nil,
            do: msg(:all_matching_count, count: matching_count),
            else: msg(:all_matching)}
        </span>
        <Pyro.Components.Button
          :if={handled?(:select_all_matching) and all_selected and more_matching and not all_matching}
          :part="select_matching"
          label={if matching_count != nil,
            do: msg(:select_matching_count, count: matching_count),
            else: msg(:select_matching)}
          variant={:ghost}
          size={:sm}
          :on-click={emit(:select_all_matching)}
        />
        <p :if={handled?(:move) and not reorder_enabled} :part="note">
          <Pyro.Components.Icon name="info" size={:sm} />
          <span :part="reason">{reorder_reason || msg(:reorder_off)}</span>
          <Pyro.Components.Button
            :if={handled?(:reorder_enable)}
            :part="reorder_on"
            label={msg(:reorder_on)}
            variant={:ghost}
            size={:sm}
            icon="sort"
            :on-click={emit(:reorder_enable)}
          />
        </p>
      </div>
      <div :part="frame">
        <h2 :part="heading" :tag={heading(level)}>{label}</h2>
        <span :if={handled?(:move)} :part="help" id={id_of(:help)}>{msg(:reorder_help)}</span>
        <span
          :if={handled?(:move)}
          :part="status"
          data-picked={msg(:reorder_picked, name: "{name}", position: "{position}", count: "{count}")}
          data-moved={msg(:reorder_moved, name: "{name}", position: "{position}", count: "{count}")}
          data-dropped={msg(:reorder_dropped, name: "{name}")}
          data-cancelled={msg(:reorder_cancelled, name: "{name}")}
        ></span>
        <ul
          :part="items"
          aria-label={label}
          aria-busy={busy}
        >
          <li
            :for={item <- items}
            :key={item.id}
            :part="card"
            data-id={item.id}
            data-label={item.label}
            data-activatable={handled?(:activate) and ""}
            data-selected={item.selected == true and ""}
          >
            <div :part="head">
              <input
                :if={handled?(:selection_toggle)}
                :part="select"
                type="checkbox"
                checked={item.selected == true}
                aria-label={item.select_label || msg(:select, label: item.label)}
                :on-click={emit(:selection_toggle, id: item.id)}
              />
              <h3
                :part="title"
                :tag={heading(if level == 3 or level == 4, do: level + 1, else: 3)}
              >
                <button
                  :if={handled?(:activate)}
                  :part="open"
                  type="button"
                >
                  {item.label}
                </button>
                <span :else :part="title_text" tabindex="-1">
                  {item.label}
                </span>
              </h3>
              <div :part="meta">
                <:slot name="meta" arg={item}></:slot>
              </div>
              <div :if={not Enum.empty?(item.menu || [])} :part="menu" data-no-activate>
                <Pyro.Components.Menu
                  id={id_of(:menu) <> "-" <> item.id}
                  icon_only
                  size={:sm}
                  label={msg(:actions, label: item.label)}
                  :on-select={emit(:item_select, id: item.id, item: detail(:id))}
                >
                  <Pyro.Components.MenuItem
                    :for={entry <- item.menu || []}
                    :key={entry.id}
                    value={entry.id}
                    icon={entry.icon}
                    danger={entry.danger == true}
                    disabled={entry.disabled == true}
                    href={entry.href}
                  >
                    {entry.label}
                  </Pyro.Components.MenuItem>
                </Pyro.Components.Menu>
              </div>
              <button
                :if={handled?(:move)}
                :part="handle"
                type="button"
                aria-label={item.handle_label || msg(:move, label: item.label)}
                aria-describedby={id_of(:help)}
                disabled={not reorder_enabled}
                title={if reorder_enabled, do: msg(:drag), else: reorder_reason || msg(:reorder_off)}
              >
                <Pyro.Components.Icon name="grip" size={:sm} />
              </button>
            </div>
            <div :if={slotted?(:card)} :part="body">
              <:slot name="card" arg={item}></:slot>
            </div>
          </li>
        </ul>
        <div :if={busy} :part="busy" aria-hidden="true">
          <span :part="busy_bar"></span>
        </div>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: grid;
      gap: --space(2);
    }

    [part~="bar"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
      align-items: center;
      min-block-size: --size(control_sm);
    }

    [part~="select-all"] {
      display: inline-flex;
      gap: --space(2);
      align-items: center;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      cursor: pointer;
    }

    [part~="select-all-box"], [part~="select"] {
      flex: none;
      inline-size: --size(icon);
      block-size: --size(icon);
      margin: 0;
      accent-color: --color(primary, accent);
      cursor: pointer;
    }

    [part~="select"] {
      margin-block-start: --space(1);
    }

    [part~="matching"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="note"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
      margin: 0;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="help"], [part~="status"], [part~="heading"] {
      position: absolute;
      inline-size: 1px;
      block-size: 1px;
      margin: -1px;
      padding: 0;
      overflow: hidden;
      border: 0;
      clip-path: inset(50%);
      white-space: nowrap;
    }

    [part~="frame"] {
      position: relative;
    }

    /* After the cards, so the bar paints over them. */
    [part~="busy"] {
      position: absolute;
      inset-block-start: 0;
      inset-inline: 0;
      block-size: --border-width(strong);
      overflow: hidden;
      pointer-events: none;
    }

    [part~="busy-bar"] {
      position: absolute;
      inset-block: 0;
      inline-size: 30%;
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      animation: card-grid-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes card-grid-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="items"] {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(min(100%, 17.5rem), 1fr));
      gap: --space(4);
      margin: 0;
      padding: 0;
    }

    :host([data-busy]) [part~="items"] {
      opacity: 0.85;
      transition: opacity --duration(base) --easing(standard);
    }

    [part~="card"] {
      position: relative;
      display: flex;
      flex-direction: column;
      gap: --space(3);
      min-inline-size: 0;
      padding: --space(4);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      box-shadow: 0 1px 2px --color(neutral, muted);
      transition: border-color --duration(fast) --easing(standard), box-shadow --duration(base) --easing(standard), transform --duration(base) --easing(standard), background-color --duration(fast) --easing(standard);
    }

    [part~="card"]:is([data-activatable]) {
      cursor: pointer;
    }

    [part~="card"]:is([data-activatable]):hover {
      border-color: --color(neutral, accent);
      box-shadow: --shadow(floating);
      transform: translateY(-1px);
    }

    [part~="card"]:is([data-selected]) {
      border-color: --color(primary, accent);
      background-color: --color(primary, subtle);
    }

    [part~="card"]:has([part~="open"]:focus-visible), [part~="card"]:has([part~="title-text"]:focus-visible) {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: 2px;
    }

    /* The lift (`motion`) raises a picked card. */
    [part~="card"]:is([data-picked]) {
      border-color: --color(primary, accent);
    }

    [part~="card"]:is([data-dragging], [data-pending]) {
      opacity: 0.4;
      transform: none;
    }

    /* The drop line sits in the gap beside the card. */
    [part~="card"]:is([data-drop="before"])::before, [part~="card"]:is([data-drop="after"])::after {
      position: absolute;
      inset-block: --space(2);
      inline-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      box-shadow: 0 0 0 --border-width(control) --color(neutral, surface);
      content: "";
      pointer-events: none;
    }

    [part~="card"]:is([data-drop="before"])::before {
      inset-inline-start: calc(-1 * --space(2) - --border-width(strong) / 2);
    }

    [part~="card"]:is([data-drop="after"])::after {
      inset-inline-end: calc(-1 * --space(2) - --border-width(strong) / 2);
    }

    [part~="head"] {
      display: flex;
      gap: --space(2);
      align-items: flex-start;
      min-inline-size: 0;
    }

    [part~="title"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      margin: 0;
      font-size: --font-size(heading_sm);
      font-weight: --font-weight(strong);
      line-height: 1.25;
    }

    [part~="open"], [part~="title-text"] {
      display: block;
      max-inline-size: 100%;
      padding: --space(1) 0;
      overflow-wrap: anywhere;
      border: 0;
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      text-align: start;
    }

    [part~="open"] {
      cursor: pointer;
    }

    [part~="open"]:hover {
      color: --color(primary, contrast);
    }

    [part~="meta"] {
      display: contents;
    }

    [part~="menu"] {
      display: flex;
      flex: none;
      align-items: center;
    }

    /* A ghost icon button that grabs (no control concept: it owns the cursor). */
    [part~="handle"] {
      display: inline-grid;
      flex: none;
      place-items: center;
      inline-size: --size(control_sm);
      block-size: --size(control_sm);
      padding: 0;
      border: 0;
      border-radius: --radius(control);
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast_muted);
      cursor: grab;
      touch-action: none;
      transition: background-color --duration(fast) --easing(standard);

      &:hover:not(:disabled) {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }

      &:disabled {
        opacity: 0.5;
        cursor: not-allowed;
      }
    }

    [part~="handle"]:is([aria-pressed="true"]) {
      cursor: grabbing;
    }

    [part~="body"] {
      min-inline-size: 0;
    }

    @media (max-width: 40rem) {
      [part~="items"] {
        gap: --space(3);
      }

      [part~="card"] {
        padding: --space(3);
      }
    }
    """

    messages do
      message :reorder_picked,
              "{$name}, position {$position} of {$count}. Picked up. Use the arrow keys to move, Space or Enter to drop, Escape to cancel.",
              doc: "The status after an item is picked up."

      message :reorder_moved, "{$name}, position {$position} of {$count}. Moved.",
        doc: "The status after a move."

      message :reorder_dropped, "{$name}. Dropped, not moved.",
        doc: "The status after a drop at the same place."

      message :reorder_cancelled, "{$name}. Move cancelled.",
        doc: "The status after a move is cancelled."

      message :select_all, "Select all", doc: "The checkbox that selects every item."

      message :select_matching, "Select all matching",
        doc: "The button that selects every matching record, when their number is unknown."

      message :select_matching_count, "Select all {$count :integer} matching",
        doc: "The button that selects every matching record, with their number."

      message :all_matching, "All matching selected",
        doc: "The bar, when every matching record is selected and their number is unknown."

      message :all_matching_count, "All {$count :integer} matching selected",
        doc: "The bar, when every matching record is selected, with their number."

      message :selected, "{$count :integer} selected",
        doc: "The number of selected items, next to the select-all checkbox."

      message :reorder_off, "Reordering is off.",
        doc: "Why the order cannot change, when the app gives no reason."

      message :reorder_on, "Turn on reorder", doc: "The button that turns on the reorder."

      message :reorder_help,
              "Drag, or press Space or Enter to pick up, the arrow keys to move, Space or Enter to drop, Escape to cancel.",
              doc: "How to move an item, for assistive technology."

      message :select, "Select {$label}", doc: "The accessible name of the checkbox of an item."
      message :actions, "Actions for {$label}", doc: "The accessible name of the menu of an item."
      message :move, "Move {$label}", doc: "The accessible name of the handle of an item."
      message :drag, "Drag to move", doc: "The tooltip of the handle of an item."
    end

    stories do
      story :default do
        props label: "Recipes",
              items: [
                %{id: "ipa", label: "West Coast IPA"},
                %{
                  id: "stout",
                  label: "Oatmeal Stout",
                  menu: [
                    %{id: "rename", label: "Rename"},
                    %{id: "drop", label: "Remove", danger: true}
                  ]
                },
                %{id: "helles", label: "Helles"}
              ]

        handles [:activate, :item_select]
        part :open
        part :menu
        no_part :handle
        no_part :body
        text :title, "West Coast IPA"
      end

      story :selection_and_reorder do
        props label: "Recipes",
              some_selected: true,
              selected_count: 1,
              items: [
                %{id: "ipa", label: "West Coast IPA", selected: true},
                %{id: "stout", label: "Oatmeal Stout"},
                %{id: "helles", label: "Helles"}
              ]

        handles [:selection_toggle, :selection_toggle_all, :move]
        part :handle
        part :select
        part :title_text
        text :select_all, "1 selected"
      end

      # The slots get each item, with the caller's own fields.
      story :slots do
        props label: "Recipes",
              items: [
                %{id: "ipa", label: "West Coast IPA", style: "IPA · 6.5 %"},
                %{id: "stout", label: "Oatmeal Stout", style: "Stout · 5.2 %"}
              ]

        slots card: [{:arg, :style}]
        text :body, "IPA · 6.5 %"
      end

      # A grid under a heading of level 2: its own heading is h3, the
      # cards' titles h4.
      story :nested do
        props label: "Recipes", level: 3, items: [%{id: "ipa", label: "West Coast IPA"}]
        text :heading, "Recipes"
        text :title, "West Coast IPA"
      end

      story :german do
        locale "de"

        props label: "Rezepte",
              reorder_enabled: false,
              some_selected: true,
              selected_count: 1,
              items: [
                %{id: "ipa", label: "West Coast IPA", selected: true},
                %{id: "stout", label: "Oatmeal Stout"}
              ]

        handles [:selection_toggle, :selection_toggle_all, :move]
        text :select_all, "1 ausgewählt"
        text :reason, "Das Umsortieren ist aus."
      end

      # Every card of the page is selected, and more records match: the bar
      # offers them all. The caller owns the selection.
      story :select_all_matching do
        props label: "Recipes",
              all_selected: true,
              selected_count: 2,
              more_matching: true,
              items: [
                %{id: "ipa", label: "West Coast IPA", selected: true},
                %{id: "stout", label: "Oatmeal Stout", selected: true}
              ]

        handles [:selection_toggle, :selection_toggle_all, :select_all_matching]
        text :select_matching, "Select all matching"
      end

      story :german_matching do
        locale "de"

        props label: "Rezepte",
              all_selected: true,
              selected_count: 2,
              all_matching: true,
              matching_count: 48,
              items: [
                %{id: "ipa", label: "West Coast IPA", selected: true},
                %{id: "stout", label: "Oatmeal Stout", selected: true}
              ]

        handles [:selection_toggle_all, :select_all_matching]
        text :matching, "Alle 48 passenden ausgewählt"
        no_part :select_matching
      end
    end

    conformance do
      behavior "the arrows move between the titles; Enter and a click open" do
        story :default
        focus text: "West Coast IPA"
        press "ArrowRight"
        focused text: "Oatmeal Stout"
        press "End"
        focused text: "Helles"
        press "Home"
        focused text: "West Coast IPA"
        press "Enter"
        emitted :activate, id: "ipa"
        click text: "Helles"
        emitted :activate, id: "helles"
      end

      behavior "the offer selects every matching record" do
        story :select_all_matching
        click part: :select_matching
        emitted :select_all_matching
      end

      behavior "a handle moves a card with the keyboard" do
        story :selection_and_reorder
        focus part: :handle
        press "Enter"
        attrs part: :handle, "aria-pressed": "true"
        press "ArrowRight"
        press "Enter"
        emitted :move, id: "ipa", target: "stout", position: "after"
      end
    end
  end
end
