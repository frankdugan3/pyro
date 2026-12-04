defmodule Pyro.Components.List do
  @moduledoc "A list of records: one line for each item, with a selection, a reorder and a menu."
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

  component :list do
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

    description "A list of records: one line for each item, with a selection, a reorder and a menu."

    guide """
    Use a list for records that read as one line each, such as the batches
    of a brew day. Each item of `items` has an id and a label, and may be
    selected and have the label of its checkbox, the label of its drag
    handle and a menu. The `item` slot renders the line of an item and the
    `meta` slot a decoration at its end, such as the avatars of the users
    who edit it; both get the item whole (with fields of the caller's own).

    When someone handles `activate`, the whole line opens the item: a
    click or Enter sends `activate`. The body of a line lets the pointer
    through to the open button, so put the links and buttons of a line in
    the `meta` slot or the menu; a click on them does not open the line.
    Up, Down, Home and End move between the lines; the list has one tab
    stop.

    When someone handles `selection_toggle`, each line has a checkbox that
    sends it; when someone handles `selection_toggle_all`, the bar above the
    list has a header checkbox that sends it. When someone handles `move`,
    each line has a drag handle: a drag or the keyboard (Space or Enter
    picks up, the arrow keys move, Space or Enter drops, Escape cancels)
    sends `move`. The caller moves the item; until its items come back, the
    line is marked pending. CardGrid is the same collection as cards.
    """

    controller "collection.ts", emits: [:move]

    roving :items do
      on :items
      items :open
      tab_stop true
      orientation :vertical
      wrap false
      activate :activate
    end

    reorder :items do
      items :item
      handle :handle
      status :status
      emit :move
    end

    motion :items do
      items :item
      lift :raise
      slide
    end

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the list."

    collection :items do
      doc "The items, in order. The slots get each item."
      shape @fields
      item_slot :item
      item_doc "The line of an item. It gets the item. Without it, the line shows the label."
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

    slot :meta, arg: @item, doc: "The decoration at the end of a line, such as avatars."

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
    <div data-layout="list">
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
            :part="item"
            data-id={item.id}
            data-label={item.label}
            data-activatable={handled?(:activate) and ""}
            data-selected={item.selected == true and ""}
          >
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
            <input
              :if={handled?(:selection_toggle)}
              :part="select"
              type="checkbox"
              checked={item.selected == true}
              aria-label={item.select_label || msg(:select, label: item.label)}
              :on-click={emit(:selection_toggle, id: item.id)}
            />
            <div :part="content">
              <button
                :if={handled?(:activate)}
                :part="open"
                type="button"
                aria-label={item.label}
              ></button>
              <div :part="body">
                <:slot name="item" arg={item}>{item.label}</:slot>
              </div>
            </div>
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
      display: block;
    }

    [part~="bar"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2) --space(4);
      align-items: center;
      min-block-size: --size(control_sm);
      padding-block-end: --space(2);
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

    [part~="frame"] {
      position: relative;
    }

    /* After the items, so the bar paints over them. */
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
      animation: list-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes list-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="help"], [part~="status"] {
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

    [part~="items"] {
      margin: 0;
      padding: 0;
      overflow: hidden;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    :host([data-busy]) [part~="items"] {
      opacity: 0.85;
      transition: opacity --duration(base) --easing(standard);
    }

    [part~="item"] {
      position: relative;
      display: flex;
      gap: --space(3);
      align-items: center;
      min-block-size: --size(control_lg);
      padding: --space(2) --space(3);
      background-color: --color(neutral, surface);
      transition: background-color --duration(fast) --easing(standard);
    }

    [part~="item"]:not(:first-child) {
      border-block-start: solid --border-width(control) --color(neutral, muted);
    }

    [part~="item"]:is([data-activatable]) {
      cursor: pointer;
    }

    [part~="item"]:is([data-activatable]):hover {
      background-color: --color(neutral, hover);
    }

    [part~="item"]:is([data-selected]) {
      background-color: --color(primary, subtle);
    }

    /* The outline is inside the item, so the next item does not cover it. */
    [part~="item"]:has([part~="open"]:focus-visible) {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    [part~="item"]:is([data-picked]) {
      background-color: --color(primary, subtle);
      box-shadow: inset --border-width(strong) 0 0 --color(primary, accent);
    }

    [part~="item"]:is([data-dragging], [data-pending]) {
      opacity: 0.45;
    }

    /* The drop line sits inside the item's edge, so no neighbor covers it. */
    [part~="item"]:is([data-drop="before"])::before, [part~="item"]:is([data-drop="after"])::after {
      position: absolute;
      inset-inline: 0;
      block-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      content: "";
      pointer-events: none;
    }

    [part~="item"]:is([data-drop="before"])::before {
      inset-block-start: 0;
    }

    [part~="item"]:is([data-drop="after"])::after {
      inset-block-end: 0;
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

    [part~="content"] {
      position: relative;
      flex: 1 1 auto;
      min-inline-size: 0;
    }

    [part~="open"] {
      position: absolute;
      inset: calc(-1 * --space(2)) calc(-1 * --space(3));
      padding: 0;
      border: 0;
      outline: none;
      background-color: transparent;
      cursor: pointer;
    }

    /* The body lets the pointer through to the open button under it, so a
       click anywhere on the line opens the item. */
    [part~="body"] {
      position: relative;
      pointer-events: none;
    }

    /* The meta part has no box, so an empty one takes no gap. */
    [part~="meta"] {
      display: contents;
    }

    [part~="menu"] {
      position: relative;
      display: flex;
      flex: none;
      align-items: center;
    }

    @media (max-width: 40rem) {
      [part~="item"] {
        gap: --space(2);
        align-items: flex-start;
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
        props label: "Batches",
              items: [
                %{id: "b1", label: "B-2026-041"},
                %{
                  id: "b2",
                  label: "B-2026-042",
                  menu: [
                    %{id: "rename", label: "Rename"},
                    %{id: "drop", label: "Remove", danger: true}
                  ]
                },
                %{id: "b3", label: "B-2026-043"}
              ]

        handles [:activate, :item_select]
        part :open
        part :menu
        no_part :handle
        text :body, "B-2026-041"
      end

      story :selection_and_reorder do
        props label: "Hops",
              some_selected: true,
              selected_count: 1,
              items: [
                %{id: "citra", label: "Citra", selected: true},
                %{id: "mosaic", label: "Mosaic"},
                %{id: "simcoe", label: "Simcoe"}
              ]

        handles [:selection_toggle, :selection_toggle_all, :move]
        part :handle
        part :select
        part :select_all
        part :status
        text :select_all, "1 selected"
      end

      story :reorder_off do
        props label: "Hops",
              reorder_enabled: false,
              reorder_reason: "Sorted by name.",
              items: [%{id: "citra", label: "Citra"}, %{id: "mosaic", label: "Mosaic"}]

        handles [:move, :reorder_enable]
        text :reason, "Sorted by name."
        part :reorder_on
      end

      # The slots get each item, with the caller's own fields.
      story :slots do
        props label: "Batches",
              items: [
                %{id: "b1", label: "B-2026-041", style: "IPA"},
                %{id: "b2", label: "B-2026-042", style: "Stout"}
              ]

        slots item: [{:arg, :label}, " · ", {:arg, :style}]
        text :body, "B-2026-041 · IPA"
      end

      story :german do
        locale "de"

        props label: "Hopfen",
              reorder_enabled: false,
              some_selected: true,
              selected_count: 1,
              items: [
                %{id: "citra", label: "Citra", selected: true},
                %{id: "mosaic", label: "Mosaic"}
              ]

        handles [:selection_toggle, :selection_toggle_all, :move]
        text :select_all, "1 ausgewählt"
        text :reason, "Das Umsortieren ist aus."
      end

      # Every item of the page is selected, and more records match: the bar
      # offers them all. The caller owns the selection.
      story :select_all_matching do
        props label: "Batches",
              all_selected: true,
              selected_count: 2,
              more_matching: true,
              matching_count: 120,
              items: [
                %{id: "b1", label: "B-2026-041", selected: true},
                %{id: "b2", label: "B-2026-042", selected: true}
              ]

        handles [:selection_toggle, :selection_toggle_all, :select_all_matching]
        text :select_all, "2 selected"
        text :select_matching, "Select all 120 matching"
        no_part :matching
      end

      story :all_matching do
        props label: "Batches",
              all_selected: true,
              selected_count: 2,
              all_matching: true,
              items: [
                %{id: "b1", label: "B-2026-041", selected: true},
                %{id: "b2", label: "B-2026-042", selected: true}
              ]

        handles [:selection_toggle, :selection_toggle_all, :select_all_matching]
        text :matching, "All matching selected"
        no_part :select_matching
      end

      story :german_matching do
        locale "de"

        props label: "Sude",
              all_selected: true,
              selected_count: 2,
              more_matching: true,
              matching_count: 120,
              items: [
                %{id: "b1", label: "B-2026-041", selected: true},
                %{id: "b2", label: "B-2026-042", selected: true}
              ]

        handles [:selection_toggle_all, :select_all_matching]
        text :select_matching, "Alle 120 passenden auswählen"
      end
    end

    conformance do
      behavior "Up, Down, Home and End move between the lines; Enter and a click open" do
        story :default
        focus label: "B-2026-041"
        press "ArrowDown"
        focused label: "B-2026-042"
        press "End"
        focused label: "B-2026-043"
        press "Home"
        focused label: "B-2026-041"
        press "Enter"
        emitted :activate, id: "b1"
        click text: "B-2026-043"
        emitted :activate, id: "b3"
      end

      behavior "the checkboxes send the selection" do
        story :selection_and_reorder
        click part: :select_all_box
        emitted :selection_toggle_all
        click part: :select
        emitted :selection_toggle, id: "citra"
      end

      behavior "a handle picks up, moves and drops with the keyboard" do
        story :selection_and_reorder
        focus part: :handle
        press " "
        attrs part: :handle, "aria-pressed": "true"
        press "ArrowDown"
        press " "
        emitted :move, id: "citra", target: "mosaic", position: "after"
      end

      behavior "the offer selects every matching record" do
        story :select_all_matching
        click part: :select_matching
        emitted :select_all_matching
      end

      behavior "Escape cancels a move" do
        story :selection_and_reorder
        focus part: :handle
        press "Enter"
        press "ArrowDown"
        press "Escape"
        not_emitted :move
      end
    end
  end
end
