defmodule Pyro.Components.TreeView do
  @moduledoc "A tree of records (the ARIA tree pattern), with lazy children and Load more."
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

  @node {:map,
         [
           id: :string,
           parent: {:optional, :string},
           label: :string,
           expandable: {:optional, :boolean},
           expanded: {:optional, :boolean},
           loading: {:optional, :boolean},
           dim: {:optional, :boolean},
           has_more: {:optional, :boolean},
           menu: {:optional, {:list, @entry}}
         ], open: true}

  component :tree_view do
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

    description "A tree of records (the ARIA tree pattern), with lazy children and Load more."

    guide """
    Use a tree for records with a parent, such as the locations of a
    warehouse. `items` is a flat list: each item has an id, a label and
    the id of its `parent` (none at the top), in order within its parent,
    and may be expandable, expanded, loading, dim, have more children to
    load (`has_more`) and a menu. The caller owns the open items: a click
    on the toggle, Right and Left send `toggle`, and the caller sets
    `expanded` and adds the children. An expanded item that is `loading`
    shows a spinner while the caller reads them. The `content` slot
    renders the line of an item, which it gets whole (with fields of the
    caller's own); without it, the line shows the label.

    The tree has one tab stop. Up and Down move between the visible items,
    Right opens an item or goes to its first child, Left closes it or goes
    to its parent, Home and End go to the first and the last item, a letter
    goes to the next item that starts with it, Enter and a click send
    `activate`, and `*` sends `expand_siblings`. When someone handles
    `load_more`, a level with more ends with a Load more button that sends
    `load_more` with the id of its parent (none at the top).

    An item's menu is a button inside the line, which a tree item may not
    hold for assistive technology. When the items have menus, set `grid`:
    the tree is a tree grid (the ARIA treegrid pattern), each item a row
    with a cell for its line and a cell for its menu. Up and Down move
    between the rows, Right opens a closed row and else goes to the row's
    menu, Left closes an open row and else goes to its parent, and Left on
    the menu goes back to the row. The tree grid has one tab stop.

    When someone handles `move`, each item has a drag handle, and the items
    move in the tree: a drag of the handle, or the keyboard on it (Space or
    Enter picks up, Up and Down move the drop place between the visible
    items, Right goes one level deeper, inside the item above, Left one
    level up, Space or Enter drops, Escape cancels) sends `move` with the
    item, the target item and the position: `before` or `after` the target
    (a sibling), `inside` it (its last child), or `last` (the end of the top
    level). A drop is never offered inside the item itself or its
    descendants. The caller moves the item; until its items come back, the
    item is marked pending. Set `grid` too, so the handles are reached with
    Right from a row, as the menus are. With `reorder_enabled` false, the
    handles are disabled and a note says why (`reorder_reason`).
    """

    controller "tree_view.ts", emits: [:toggle, :expand_siblings, :load_more, :move]

    # The tree items, or the rows in grid mode: each mode makes only its own
    # focusable (`tabindex`), so the other's elements are not items.
    roving :items do
      on :tree
      items [:item, :row, :more]
      tab_stop true
      layout :tree
      typeahead true
      expand :toggle
      activate :activate
    end

    reorder :items do
      items :item
      handle :handle
      drag :row
      nest true
      status :status
      emit :move
    end

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the tree."

    # Whole: the tree nests each item under its parent.
    collection :items do
      doc "The items, each with the id of its parent, in order within it."
      shape @node
      whole true
    end

    prop :has_more, :boolean, default: false, doc: "When true, the top level has more items."

    prop :grid, :boolean,
      default: false,
      reflect?: true,
      doc:
        "When true, the tree is an ARIA tree grid: each item is a row with a cell for its line and a cell for its menu, so the menu is reachable with the arrow keys. Set it when the items have menus."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the items refresh. The items stay."

    prop :reorder_enabled, :boolean,
      default: true,
      doc: "When false, the handles are disabled and a note tells why."

    prop :reorder_reason, :string, text?: true, doc: "Why the handles are disabled."

    slot :content,
      arg: @node,
      doc: "The line of an item. It gets the item. Without it, the line shows the label."

    event :toggle,
      detail: [id: :string, expanded: :boolean],
      doc: "The user opened or closed an item; `expanded` is the state asked for."

    event :expand_siblings, detail: [id: :string], doc: "The user pressed `*` on an item."
    event :activate, detail: [id: :string], doc: "The user opened an item, with Enter or a click."

    event :load_more,
      detail: [parent: {:optional, :string}],
      doc:
        "The user asked for more items of a level; `parent` is its parent's id, none at the top."

    event :move,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :inside, :last]}
      ],
      doc:
        "The user moved the item `id` `before` or `after` the item `target` (as its sibling), `inside` it (as its last child), or to the end of the top level (`last`)."

    event :item_select,
      detail: [id: :string, item: :string],
      doc: "The user chose an entry of an item's menu: `id` is the tree item, `item` the entry."

    announce :status

    helper :list_tag do
      arg :grid, :boolean
      returns :string
      doc "The tag of a list of items: a treegrid's rows are no list, so they are divs."
      examples [{[false], "ul"}, {[true], "div"}]

      body do
        if grid, do: "div", else: "ul"
      end
    end

    helper :item_tag do
      arg :grid, :boolean
      returns :string
      doc "The tag of an item: `li` in a list, else a div."
      examples [{[false], "li"}, {[true], "div"}]

      body do
        if grid, do: "div", else: "li"
      end
    end

    fragment :level,
             ~PYRO"""
             <li
               :for={{item, i} <- Enum.with_index(Enum.filter(items, &(&1.parent == parent)))}
               :key={item.id}
               :tag={item_tag(grid)}
               :part="item"
               role={if grid, do: "none", else: "treeitem"}
               data-id={item.id}
               data-label={item.label}
               data-dim={item.dim == true and ""}
               aria-level={if grid, do: nil, else: depth}
               aria-setsize={if grid,
                 do: nil,
                 else: if(more, do: -1, else: Enum.count(Enum.filter(items, &(&1.parent == parent))))}
               aria-posinset={if grid, do: nil, else: i + 1}
               aria-expanded={if item.expandable == true and not grid,
                 do: item.expanded == true,
                 else: nil}
               tabindex={if grid, do: nil, else: -1}
               :keys="*.self -> emit(:expand_siblings, id: item.id)  # Open the item and its siblings"
             >
               <div
                 :part="row"
                 role={if grid, do: "row", else: nil}
                 data-id={if grid, do: item.id, else: nil}
                 data-label={if grid, do: item.label, else: nil}
                 aria-level={if grid, do: depth, else: nil}
                 aria-setsize={if grid,
                   do: if(more, do: -1, else: Enum.count(Enum.filter(items, &(&1.parent == parent)))),
                   else: nil}
                 aria-posinset={if grid, do: i + 1, else: nil}
                 aria-expanded={if item.expandable == true and grid,
                   do: item.expanded == true,
                   else: nil}
                 tabindex={if grid, do: -1, else: nil}
                 :keys="
                   *.self                                                                                                                                    -> emit(:expand_siblings, id: item.id)  # Open the item and its siblings
                   InlineEnd.self when grid and (item.expandable != true or item.expanded == true) and (handled?(:move) or not Enum.empty?(item.menu || [])) -> controller(:to_menu)                 # To the row's menu
                   InlineStart.self when grid and not (item.expandable == true and item.expanded == true) and depth > 1                                      -> controller(:to_parent)               # To the parent row
                 "
               >
                 <span
                   :if={item.expandable == true}
                   :part="toggle"
                   aria-hidden="true"
                   data-open={item.expanded == true and ""}
                   title={if item.expanded == true, do: msg(:collapse), else: msg(:expand)}
                 >
                   <Pyro.Components.Spinner :if={item.loading == true} size={:sm} />
                   <Pyro.Components.Icon :else :part="chevron" name="chevron-right" size={:sm} />
                 </span>
                 <span :else :part="spacer" aria-hidden="true"></span>
                 <div :part="content" role={if grid, do: "gridcell", else: nil}>
                   <:slot name="content" arg={item}>{item.label}</:slot>
                 </div>
                 <div
                   :if={grid or not Enum.empty?(item.menu || []) or handled?(:move)}
                   :part="menu"
                   role={if grid, do: "gridcell", else: nil}
                   data-no-activate
                   :keys="
                     InlineStart when grid -> controller(:cell_back) |> pass()  # Back to the row
                     InlineEnd when grid   -> controller(:cell_next) |> pass()
                   "
                 >
                   <button
                     :if={handled?(:move)}
                     :part="handle"
                     type="button"
                     aria-label={msg(:move, label: item.label)}
                     aria-describedby={id_of(:help)}
                     disabled={not reorder_enabled}
                     title={if reorder_enabled, do: msg(:drag), else: reorder_reason || msg(:reorder_off)}
                   >
                     <Pyro.Components.Icon name="grip" size={:sm} />
                   </button>
                   <Pyro.Components.Menu
                     :if={not Enum.empty?(item.menu || [])}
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
               </div>
               <ul
                 :if={item.expanded == true and
                   (item.has_more == true or Enum.any?(items, &(&1.parent == item.id)))}
                 :tag={list_tag(grid)}
                 :part="group"
                 role={if grid, do: "none", else: "group"}
                 aria-busy={item.loading == true}
               >
                 <.level parent={item.id} depth={depth + 1} more={item.has_more == true} />
               </ul>
               <div
                 :if={item.expanded == true and item.loading == true}
                 :part="loading"
                 role={if grid, do: "row", else: nil}
               >
                 <Pyro.Components.Spinner size={:sm} />
                 <span role={if grid, do: "gridcell", else: nil}>{msg(:loading)}</span>
               </div>
             </li>
             <li
               :if={more and handled?(:load_more)}
               :tag={item_tag(grid)}
               :part="more"
               role={if grid, do: "row", else: "treeitem"}
               aria-level={depth}
               tabindex="-1"
               data-more
               data-parent={parent}
               :keys="
                 Enter.self                               -> emit(:load_more, parent: parent)  # Load more
                 InlineStart.self when grid and depth > 1 -> controller(:to_parent)            # To the parent row
               "
             >
               <Pyro.Components.Icon name="plus" size={:sm} />
               <span role={if grid, do: "gridcell", else: nil}>{msg(:load_more)}</span>
             </li>
             """,
             args: [parent: {:optional, :string}, depth: :integer, more: :boolean]

    template ~PYRO"""
    <div>
      <p :if={handled?(:move) and not reorder_enabled} :part="note">
        {reorder_reason || msg(:reorder_off)}
      </p>
      <span :if={handled?(:move)} :part="help" id={id_of(:help)}>{msg(:reorder_help)}</span>
      <span
        :if={handled?(:move)}
        :part="status"
        data-picked={msg(:reorder_picked, name: "{name}", position: "{position}", count: "{count}")}
        data-place={msg(:reorder_place,
          name: "{name}",
          position: "{position}",
          count: "{count}",
          parent: "{parent}"
        )}
        data-place-top={msg(:reorder_place_top,
          name: "{name}",
          position: "{position}",
          count: "{count}"
        )}
        data-moved={msg(:reorder_moved, name: "{name}", position: "{position}", count: "{count}")}
        data-dropped={msg(:reorder_dropped, name: "{name}")}
        data-cancelled={msg(:reorder_cancelled, name: "{name}")}
      ></span>
      <div
        :if={grid}
        :part="tree"
        role="treegrid"
        aria-label={label}
        aria-busy={busy}
        :on-click={controller(:clicked)}
      >
        <.level parent={nil} depth={1} more={has_more} />
      </div>
      <ul
        :else
        :part="tree"
        role="tree"
        aria-label={label}
        aria-busy={busy}
        :on-click={controller(:clicked)}
      >
        <.level parent={nil} depth={1} more={has_more} />
      </ul>
      <div :if={busy} :part="busy" aria-hidden="true">
        <span :part="busy_bar"></span>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: block;
    }

    /* After the tree, so the bar paints over it. */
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
      animation: tree-view-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes tree-view-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="tree"] {
      margin: 0;
      padding: --space(1);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    :host([data-busy]) [part~="tree"] {
      opacity: 0.85;
      transition: opacity --duration(base) --easing(standard);
    }

    [part~="item"] {
      position: relative;
      display: block;
      outline: none;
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

    [part~="note"] {
      margin: 0 0 --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="item"]:is([data-picked]) > [part~="row"] {
      background-color: --color(primary, subtle);
      box-shadow: inset --border-width(strong) 0 0 --color(primary, accent);
    }

    [part~="item"]:is([data-dragging], [data-pending]) {
      opacity: 0.45;
    }

    /* The copy of an item that follows the pointer. */
    [part~="item"]:is([data-ghost]) {
      border-radius: --radius(small);
      background-color: --color(neutral, surface);
      box-shadow: --shadow(floating);
    }

    /* The drop line sits inside the item's edge (after its children for
       `after`), so no neighbor covers it; `inside` marks the item's row. */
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

    [part~="item"]:is([data-drop="inside"]) > [part~="row"] {
      outline: dashed --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
      background-color: --color(primary, subtle);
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

    [part~="row"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      min-block-size: --size(control);
      padding-block: --space(1);
      padding-inline: --space(1) --space(2);
      border-radius: --radius(small);
      cursor: pointer;
      transition: background-color --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
      }
    }

    /* The focus is on the tree item, which holds its group, so the row of
       the focused item shows it. */
    [part~="item"]:focus > [part~="row"] {
      background-color: --color(primary, subtle);
    }

    [part~="item"]:focus-visible > [part~="row"] {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    /* In grid mode the row itself takes the focus. */
    [part~="row"]:focus {
      outline: none;
      background-color: --color(primary, subtle);
    }

    [part~="row"]:focus-visible {
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    [part~="item"]:is([data-dim]) {
      color: --color(neutral, contrast_muted);
    }

    [part~="toggle"], [part~="spacer"] {
      display: inline-grid;
      flex: none;
      place-items: center;
      inline-size: --size(control_sm);
      block-size: --size(control_sm);
      border-radius: --radius(small);
    }

    [part~="toggle"] {
      color: --color(neutral, contrast_muted);
      cursor: pointer;
      transition: rotate --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, active);
        color: --color(neutral, contrast);
      }
    }

    [part~="chevron"] {
      display: inline-flex;
    }

    [part~="toggle"]:is([data-open]) {
      rotate: 90deg;
    }

    [part~="content"] {
      flex: 1 1 auto;
      min-inline-size: 0;
    }

    [part~="menu"] {
      display: flex;
      flex: none;
      opacity: 0.4;
      transition: opacity --duration(fast) --easing(standard);

      &:focus-within, &:hover {
        opacity: 1;
      }
    }

    /* Each level is a box inside its item, indented by its padding; the
       line runs under the parent's toggle. */
    [part~="group"] {
      position: relative;
      margin: 0;
      padding: 0;
      padding-inline-start: --space(6);

      &::before {
        position: absolute;
        inset-block: 0 --space(2);
        inset-inline-start: calc(--space(1) + --size(control_sm) / 2);
        border-inline-start: solid --border-width(control) --color(neutral, muted);
        content: "";
        pointer-events: none;
      }
    }

    /* Load more is the last item of its level: Enter or a click loads. */
    [part~="more"] {
      border-radius: --radius(small);
      outline: none;
      font-weight: --font-weight(medium);
      cursor: pointer;

      &:hover {
        background-color: --color(neutral, hover);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="loading"], [part~="more"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      min-block-size: --size(control);
      padding-inline: calc(--space(1) + --space(2)) --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }
    """

    messages do
      message :collapse, "Collapse", doc: "The tooltip of the toggle of an open item."
      message :expand, "Expand", doc: "The tooltip of the toggle of a closed item."
      message :actions, "Actions for {$label}", doc: "The accessible name of the menu of an item."
      message :load_more, "Load more", doc: "The text of the button that loads more items."
      message :loading, "Loading…", doc: "The text of an item whose children load."
      message :move, "Move {$label}", doc: "The accessible name of the handle of an item."
      message :drag, "Drag to move", doc: "The tooltip of the handle of an item."

      message :reorder_off, "Moving is off.",
        doc: "Why the items cannot move, when the app gives no reason."

      message :reorder_help,
              "Drag, or press Space or Enter to pick up, Up and Down to move, Right and Left to change the level, Space or Enter to drop, Escape to cancel.",
              doc: "How to move an item, for assistive technology."

      message :reorder_picked,
              "{$name}, position {$position} of {$count}. Picked up. Use Up and Down to move, Right and Left to change the level, Space or Enter to drop, Escape to cancel.",
              doc: "The status after an item is picked up."

      message :reorder_place, "{$name}, position {$position} of {$count} in {$parent}.",
        doc: "The status after the drop place of a picked-up item changed, under a parent."

      message :reorder_place_top, "{$name}, position {$position} of {$count} at the top level.",
        doc: "The status after the drop place of a picked-up item changed, at the top level."

      message :reorder_moved, "{$name}, position {$position} of {$count}. Moved.",
        doc: "The status after a move."

      message :reorder_dropped, "{$name}. Dropped, not moved.",
        doc: "The status after a drop at the same place."

      message :reorder_cancelled, "{$name}. Move cancelled.",
        doc: "The status after a move is cancelled."
    end

    stories do
      story :default do
        props label: "Locations",
              items: [
                %{id: "cellar", label: "Cellar", expandable: true, expanded: true},
                %{id: "t1", parent: "cellar", label: "Tank 1"},
                %{
                  id: "t2",
                  parent: "cellar",
                  label: "Tank 2",
                  menu: [
                    %{id: "rename", label: "Rename"},
                    %{id: "drop", label: "Remove", danger: true}
                  ]
                },
                %{id: "store", label: "Store", expandable: true, expanded: false},
                %{id: "office", label: "Office", dim: true}
              ]

        handles [:toggle, :expand_siblings, :activate, :item_select]
        part :group
        part :menu
        text :content, "Cellar"
      end

      # Grid mode: the rows and their menu cells.
      story :grid do
        props label: "Locations",
              grid: true,
              items: [
                %{id: "cellar", label: "Cellar", expandable: true, expanded: true},
                %{
                  id: "t1",
                  parent: "cellar",
                  label: "Tank 1",
                  menu: [
                    %{id: "rename", label: "Rename"},
                    %{id: "drop", label: "Remove", danger: true}
                  ]
                },
                %{id: "store", label: "Store", expandable: true, expanded: false}
              ]

        handles [:toggle, :activate, :item_select]
        root attrs: [data_grid: true]
        part :row
        part :menu
      end

      story :loading do
        props label: "Locations",
              has_more: true,
              items: [
                %{id: "cellar", label: "Cellar", expandable: true, expanded: true, loading: true},
                %{id: "store", label: "Store"}
              ]

        handles [:load_more]
        part :loading
        part :more
      end

      # The `content` slot gets each item, with the caller's own fields.
      story :content do
        props label: "Locations",
              items: [
                %{id: "cellar", label: "Cellar", note: "12 °C"},
                %{id: "store", label: "Store", note: "18 °C"}
              ]

        slots content: [{:arg, :label}, " · ", {:arg, :note}]
        text :content, "Cellar · 12 °C"
      end

      # Moves: a handle in each row's menu cell, the tree a tree grid.
      story :reorder do
        props label: "Locations",
              grid: true,
              items: [
                %{id: "cellar", label: "Cellar", expandable: true, expanded: true},
                %{id: "t1", parent: "cellar", label: "Tank 1"},
                %{id: "t2", parent: "cellar", label: "Tank 2"},
                %{id: "store", label: "Store"},
                %{id: "office", label: "Office"}
              ]

        handles [:toggle, :activate, :move]
        part :handle
        part :status
      end

      story :reorder_off do
        props label: "Locations",
              grid: true,
              reorder_enabled: false,
              reorder_reason: "Sorted by name.",
              items: [
                %{id: "cellar", label: "Cellar"},
                %{id: "store", label: "Store"}
              ]

        handles [:move]
        part :note
        text :note, "Sorted by name."
      end

      story :german do
        locale "de"

        props label: "Orte",
              has_more: true,
              items: [
                %{id: "cellar", label: "Keller", expandable: true, expanded: true, loading: true},
                %{id: "store", label: "Lager", expandable: true}
              ]

        handles [:load_more]
        text :loading, "Wird geladen…"
        text :more, "Mehr laden"
      end
    end

    conformance do
      behavior "the arrows move, Right opens and goes in, Left goes out and closes" do
        story :default
        focus text: "Cellar"
        press "ArrowDown"
        focused text: "Tank 1"
        press "ArrowLeft"
        focused text: "Cellar"
        press "ArrowLeft"
        emitted :toggle, id: "cellar", expanded: false
        press "End"
        focused text: "Office"
        press "ArrowUp"
        focused text: "Store"
        press "ArrowRight"
        emitted :toggle, id: "store", expanded: true
      end

      behavior "a letter finds an item, Enter and * send their events" do
        story :default
        focus text: "Cellar"
        press "t"
        focused text: "Tank 1"
        press "Enter"
        emitted :activate, id: "t1"
        press "*"
        emitted :expand_siblings, id: "t1"
      end

      behavior "a click on the toggle sends toggle, on the item activate" do
        story :default
        click text: "Office"
        emitted :activate, id: "office"
        focused text: "Office"
      end

      behavior "a tree grid: rows, Right to the menu and Left back, Left to the parent" do
        story :grid
        attrs part: :tree, role: "treegrid"
        focus text: "Cellar"
        attrs text: "Cellar", role: "row", aria_expanded: "true", aria_level: "1"
        press "ArrowDown"
        focused text: "Tank 1"
        press "ArrowRight"
        focused label: "Actions for Tank 1"
        attrs label: "Actions for Tank 1", tabindex: "-1"
        press "ArrowLeft"
        focused text: "Tank 1"
        press "ArrowLeft"
        focused text: "Cellar"
        press "ArrowLeft"
        emitted :toggle, id: "cellar", expanded: false
        press "End"
        focused text: "Store"
        press "ArrowRight"
        emitted :toggle, id: "store", expanded: true
        press "Enter"
        emitted :activate, id: "store"
      end

      behavior "a tree grid's menu opens from its cell and sends item_select" do
        story :grid
        focus text: "Tank 1"
        press "ArrowRight"
        press "ArrowDown"
        focused text: "Rename"
        press "Enter"
        emitted :item_select, id: "t1", item: "rename"
      end

      behavior "a handle picks up; Down and Right move the item inside another" do
        story :reorder
        focus label: "Move Tank 1"
        press " "
        attrs label: "Move Tank 1", aria_pressed: "true"
        press "ArrowDown"
        press "ArrowRight"
        press " "
        emitted :move, id: "t1", target: "t2", position: "inside"
      end

      behavior "Up moves an item before another, at that item's level" do
        story :reorder
        focus label: "Move Store"
        press "Enter"
        press "ArrowUp"
        press "Enter"
        emitted :move, id: "store", target: "t2", position: "before"
      end

      behavior "Left moves an item out of its parent" do
        story :reorder
        focus label: "Move Tank 2"
        press " "
        press "ArrowLeft"
        press " "
        emitted :move, id: "t2", target: "store", position: "before"
      end

      behavior "Escape cancels a move" do
        story :reorder
        focus label: "Move Office"
        press " "
        press "ArrowUp"
        press "Escape"
        not_emitted :move
      end

      behavior "Load more is the last item: a click or Enter sends the parent's id" do
        story :loading
        click part: :more
        emitted :load_more, parent: nil
        focus text: "Store"
        press "ArrowDown"
        focused part: :more
        press "Enter"
        emitted :load_more, parent: nil
      end
    end
  end
end
