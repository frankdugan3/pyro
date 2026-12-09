defmodule Pyro.Components.KanbanBoard do
  @moduledoc "A kanban board: lanes of cards that move by drag and drop and by the keyboard."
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

  @card {:map,
         [
           id: :string,
           label: :string,
           menu: {:optional, {:list, @entry}},
           handle_label: {:optional, :string}
         ], open: true}

  @user {:map, [id: :string, name: :string, initials: :string]}

  @lane {:map,
         [
           id: :string,
           label: :string,
           count: {:optional, :integer},
           limit: {:optional, :integer},
           decoration: {:optional, {:enum, [:neutral, :info, :success, :warning, :danger]}},
           cards: {:list, @card},
           has_more: {:optional, :boolean},
           loading: {:optional, :boolean},
           menu: {:optional, {:list, @entry}},
           editing: {:optional, :boolean},
           movable: {:optional, :boolean}
         ]}

  @row {:map,
        [
          id: :string,
          label: :string,
          count: {:optional, :integer},
          lanes: {:list, @lane}
        ]}

  component :kanban_board do
    propagate [:color, :cursor, :font, :font_family, :font_size, :text_align, :white_space]
    description "A kanban board: lanes of cards that move by drag and drop and by the keyboard."

    guide """
    Each lane of `lanes` is a list labelled by its header: an id, a label,
    its cards, and may have a count (the number of its cards without it), a
    limit (a work-in-progress limit: the header shows the count against it,
    a lane at its limit is full and takes no card from another lane, and a
    lane over it is marked), a
    decoration (a status color), more cards to load (`has_more`), `loading`
    (three placeholder cards while it is empty), a menu and `editing` (its
    name in an input, when someone handles `rename_lane`). Each card has an
    id and a label, and may have a menu; the `content` slot renders its body
    (the label without it) and the `meta` slot its footer, and both get the
    card whole.

    For swimlanes, set `rows`: rows across the lanes by another field, such
    as the assignee. Each row has an id, a label, maybe a count (the sum of
    its cards without it) and its own lanes with their cards, in the order
    of `lanes`, which then gives the heads of the columns (the label, the
    count, the limit and the decoration; give each row's lane the whole
    lane's count and limit, so a full lane is full in every row). In rows,
    lanes do not move and Add lane does not show; a card moves to any lane
    of any row, and `move_card` sends the row too. Left and Right go
    through the lanes of every row in order, and a card picked up goes on
    past the end of its lane into the same lane of the next row.

    Enter or a click opens a card (`activate`); the arrow keys move between
    the cards, Up and Down in a lane, Left and Right to the next lanes.
    When someone handles `move_card`, each card has a drag handle: a drag
    or the keyboard (Space or Enter picks up, Up and Down move in the lane,
    Left and Right to the next lane, Space or Enter drops, Escape cancels)
    sends `move_card` with the card, its new lane (`group`), the target card
    and the position. The caller moves the card; until its lanes come back,
    the card is marked pending, and the cards that moved slide to their
    places. When someone handles `move_lane`, each lane that is not
    `movable: false` has a grip in its header and Move left and Move right
    in its menu: a drag of its header or the grip with the keyboard (Space
    picks up, Left and Right move, Space drops) sends `move_lane`. When
    someone handles `add_lane`, an Add lane button follows the last lane.
    With rows, when someone handles `add_row`, an Add row search follows
    the last row: each text typed sends `row_search`, the caller gives
    the matches in `row_options`, and the one chosen sends `add_row` (the
    caller then gives the new row, empty).

    With `presence` on, the board sends `pick_up`, `put_down` and
    `drop_target` while a card moves, and shows other users' moves: a
    dashed card with the mover's initials (`moving`), and `moving_label`
    beside them when it is set, and a line where it would drop
    (`remote_drops`). A card in `moved` with a new `at` glows
    after its slide, so a move by another user stands out.
    """

    controller "kanban_board.ts",
      emits: [
        :move_card,
        :move_lane,
        :card_menu,
        :rename_lane,
        :cancel_rename,
        :pick_up,
        :put_down,
        :drop_target,
        :pick_up_lane,
        :put_down_lane,
        :drop_target_lane
      ]

    state :adding, :boolean, default: false, doc: "Whether the Add lane form shows."

    action :open_add do
      set :adding, true
      focus :add_input
    end

    action :close_add do
      reset :add_form
      set :adding, false
      focus :add_button
    end

    action :submit_add do
      set :adding, false
      focus :add_button
      guard String.trim(value_of(:add_input)) != ""
      emit :add_lane, name: String.trim(value_of(:add_input))
      reset :add_form
    end

    roving :cards do
      on :lanes
      items :card
      tab_stop true
      layout :lanes
      activate :activate
    end

    reorder :cards do
      items :card
      handle :handle
      groups :lane
      rows :row
      drag :item
      status :status
      emit :move_card

      presence :presence do
        moving :moving
        drops :remote_drops
        pick_up :pick_up
        put_down :put_down
        drop_target :drop_target
        label :moving_label
      end
    end

    reorder :lanes do
      items :lane
      handle :lane_handle
      axis :x
      drag :lane_head
      status :status
      emit :move_lane

      presence :presence do
        moving :moving_lanes
        drops :remote_lane_drops
        pick_up :pick_up_lane
        put_down :put_down_lane
        drop_target :drop_target_lane
        label :moving_label
      end
    end

    motion :cards do
      items :card
      within :lanes
      lift :tilt

      slide do
        duration :base
        easing :standard
      end

      flash do
        moved :moved
        duration :slow
      end
    end

    motion :lanes do
      items :lane
      within :lanes
      lift :tilt
      slide
    end

    prop :label, :string, text?: true, required?: true, doc: "The accessible name of the board."
    # Whole: the cards move between the lanes, and the lanes between them.
    collection :lanes do
      doc "The lanes, in order, with their cards."
      shape @lane
      whole true
    end

    prop :rows, {:list, @row},
      default: [],
      doc:
        "Swimlanes: rows across the lanes, each with an id, a label, maybe a count (the number of its cards without it) and its own lanes of cards, in the order of `lanes`. With rows, `lanes` gives the heads of the columns (its cards are ignored) and its lanes do not move."

    prop :row_options, {:list, {:map, [value: :string, label: :string]}},
      default: [],
      doc:
        "With `rows`, what Add row offers: the results of the last `row_search` (`[%{value: \"ana\", label: \"Ana\"}]`)."

    prop :presence, :boolean,
      default: false,
      doc:
        "When true, the board shows other users' moves (`moving`, `remote_drops`) and sends its own (`pick_up`, `put_down`, `drop_target`)."

    prop :moving, {:list, {:map, [id: :string, user: @user]}},
      default: [],
      doc: "The cards that other users move now, each with the user (with `presence`)."

    prop :moving_lanes, {:list, {:map, [id: :string, user: @user]}},
      default: [],
      doc: "The lanes that other users move now, each with the user (with `presence`)."

    prop :remote_lane_drops,
         {:list,
          {:map,
           [
             id: :string,
             target: :string,
             position: {:enum, [:before, :after]},
             user: @user
           ]}},
         default: [],
         doc:
           "Where the lanes that other users move would drop (with `presence`): a line before or after the lane `target`."

    prop :moving_label, :string,
      text?: true,
      doc:
        "The text beside the mover's initials on a card that another user moves, such as \"Moving\" (with `presence`). Nil or empty: the initials only."

    prop :remote_drops,
         {:list,
          {:map,
           [
             id: :string,
             target: {:optional, :string},
             position: {:enum, [:before, :after, :last]},
             group: {:optional, :string},
             row: {:optional, :string},
             user: @user
           ]}},
         default: [],
         doc:
           "Where other users' moving cards would drop (with `presence`): a line before or after the card `target`, or at the end of the lane `group` (of the row `row`, with `rows`)."

    prop :moved, {:list, {:map, [id: :string, at: :integer]}},
      default: [],
      doc:
        "The cards that other users moved, each with a counter or a time `at`: a card whose `at` is new glows after its slide, so a card can flash twice."

    prop :busy, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, a bar shows that the board loads."

    prop :level, :integer,
      default: 2,
      doc:
        "The heading level of the lanes' titles: 2, 3 or 4 (any other is 2). The caller sets it from where the board sits in the page's outline."

    helper :heading do
      arg :level, :integer
      returns :string
      doc "The tag of a lane's title for a level: h3, h4, else h2."
      examples [{[2], "h2"}, {[3], "h3"}, {[4], "h4"}, {[1], "h2"}]

      body do: if(level == 3, do: "h3", else: if(level == 4, do: "h4", else: "h2"))
    end

    helper :at_edge do
      arg :ids, {:list, :string}
      arg :id, :string
      arg :last, :boolean
      returns :boolean

      doc "Whether `id` is the first of `ids` (the movable lanes), or with `last` the last: nothing moves past the lanes that are not movable at the start or the end, so Move left or Move right is disabled there."

      examples [
        {[["a", "b"], "a", false], true},
        {[["a", "b"], "b", false], false},
        {[["a", "b"], "b", true], true},
        {[[], "a", true], false}
      ]

      body do: if(last, do: list_last(ids) == id, else: List.first(ids) == id)
    end

    helper :at_limit do
      arg :count, :integer
      arg :limit, {:optional, :integer}
      arg :over, :boolean
      returns :boolean

      doc "Whether a lane of `count` cards is at its `limit` (full), or with `over` past it. Never without a limit."

      examples [
        {[3, 3, false], true},
        {[2, 3, false], false},
        {[3, 3, true], false},
        {[4, 3, true], true},
        {[3, nil, false], false}
      ]

      body do: limit != nil and if(over, do: count > limit, else: count >= limit)
    end

    helper :neighbor do
      arg :ids, {:list, :string}
      arg :id, :string
      arg :next, :boolean
      returns :string

      doc "The id before `id` in `ids` (all the lanes), or with `next` the one after it: the lane that Move left or Move right moves the lane past. Empty at an edge, where `at_edge` disables those items."

      examples [
        {[["a", "b", "c"], "b", false], "a"},
        {[["a", "b", "c"], "b", true], "c"},
        {[["a", "b"], "a", false], ""},
        {[["a", "b"], "b", true], ""}
      ]

      body do: if(next, do: list_after(ids, id) || "", else: list_before(ids, id) || "")
    end

    slot :content, arg: @card, doc: "The body of a card. It gets the card; the label without it."
    slot :meta, arg: @card, doc: "The footer of a card, such as its assignee. It gets the card."

    event :activate, detail: [id: :string], doc: "The user opened a card (Enter or a click)."

    event :move_card,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :last]},
        group: {:optional, :string},
        row: {:optional, :string}
      ],
      doc:
        "The user dropped the card `id` in the lane `group` (of the row `row`, with `rows`), before or after the card `target`, or last."

    event :move_lane,
      detail: [id: :string, target: :string, position: {:enum, [:before, :after]}],
      doc: "The user moved the lane `id` before or after the lane `target`."

    event :load_more, detail: [lane: :string], doc: "The user asked for more cards of a lane."

    event :card_menu,
      detail: [card: :string, item: :string],
      doc: "The user chose an item of the menu of a card."

    event :lane_menu,
      detail: [lane: :string, item: :string],
      doc: "The user chose an item of the menu of a lane."

    event :add_lane, detail: [name: :string], doc: "The user added a lane with this name."

    event :row_search,
      detail: [text: :string],
      doc: "The user typed in Add row: give the matches in `row_options`."

    event :add_row,
      detail: [value: {:optional, :string}, label: {:optional, :string}],
      doc: "The user chose a row to add (one of `row_options`); nil when the choice was cleared."

    event :rename_lane,
      detail: [lane: :string, name: :string],
      doc: "The user renamed a lane in edit mode."

    event :cancel_rename, doc: "The user left the name of a lane unchanged."

    event :pick_up,
      detail: [id: :string],
      doc: "The user picked a card up (a drag starts, or Space)."

    event :put_down,
      detail: [id: :string],
      doc: "The card picked up was put down (a drop or a cancel)."

    event :pick_up_lane,
      detail: [id: :string],
      doc: "The user picked a lane up (a drag of its header starts, or Space on its grip)."

    event :put_down_lane,
      detail: [id: :string],
      doc: "The lane picked up was put down (a drop or a cancel)."

    event :drop_target_lane,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:optional, {:enum, [:before, :after]}}
      ],
      doc: "The drop place of the lane picked up changed; none over no place."

    event :drop_target,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:optional, {:enum, [:before, :after, :last]}},
        group: {:optional, :string},
        row: {:optional, :string}
      ],
      doc: "The drop place of the card picked up changed; none over no place."

    announce :status

    lanes :lanes,
      event: :move_card,
      rows: :rows,
      add_row: :add_row,
      row_search: :row_search,
      row_options: :row_options,
      add_lane: :add_lane,
      rename_lane: :rename_lane,
      cancel_rename: :cancel_rename,
      move_lane: :move_lane,
      lane_menu: :lane_menu,
      load_more: :load_more

    fragment :cards,
             ~PYRO"""
             <ul
               :part="cards"
               aria-label={name}
               aria-busy={lane.loading == true}
             >
               <li
                 :for={card <- lane.cards}
                 :key={card.id}
                 :part="card"
                 data-id={card.id}
                 data-label={card.label}
                 tabindex="-1"
                 aria-label={card.label}
                 data-remote={if presence and
                                   Enum.any?(remote_drops, fn d ->
                                     d.target == card.id and d.position == :before
                                   end),
                                 do: "before",
                                 else:
                                   if(
                                     presence and
                                       Enum.any?(remote_drops, fn d ->
                                         d.target == card.id and d.position == :after
                                       end),
                                     do: "after",
                                     else: nil
                                   )}
                 data-moving={presence and Enum.any?(moving, fn mv -> mv.id == card.id end) and ""}
                 data-movable={handled?(:move_card) and ""}
               >
                 <span
                   :for={mv <- Enum.filter(moving, fn mv -> presence and mv.id == card.id end)}
                   :key={mv.user.id}
                   :part="mover"
                   title={mv.user.name}
                 >
                   <span :part="mover_initials">{mv.user.initials}</span>
                   <span :if={moving_label != nil and moving_label != ""} :part="mover_label">
                     {moving_label}
                   </span>
                 </span>
                 <button
                   :if={handled?(:move_card)}
                   :part="handle"
                   type="button"
                   aria-label={card.handle_label || msg(:move, label: card.label)}
                   aria-describedby={id_of(:help)}
                   aria-disabled={presence and Enum.any?(moving, fn mv -> mv.id == card.id end) and
                     "true"}
                   title={msg(:drag)}
                 >
                   <Pyro.Components.Icon name="grip" size={:sm} />
                 </button>
                 <div :part="card_content">
                   <:slot name="content" arg={card}>{card.label}</:slot>
                 </div>
                 <div :if={slotted?(:meta)} :part="card_meta">
                   <:slot name="meta" arg={card}></:slot>
                 </div>
                 <div :if={not Enum.empty?(card.menu || [])} :part="card_menu" data-no-activate>
                   <Pyro.Components.Menu
                     id={id_of(:card_menu) <> "-" <> card.id}
                     icon_only
                     size={:sm}
                     label={msg(:card_actions, label: card.label)}
                     :on-select={emit(:card_menu, card: card.id, item: detail(:id))}
                   >
                     <Pyro.Components.MenuItem
                       :for={entry <- card.menu || []}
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
               <li
                 :for={n <- 1..if(lane.loading == true and Enum.empty?(lane.cards), do: 3, else: 0)}
                 :part="skeleton"
                 aria-hidden="true"
                 data-n={n}
               >
                 <span :part="skeleton_line"></span>
                 <span :part="skeleton_line_short"></span>
               </li>
               <li :if={lane.loading != true and Enum.empty?(lane.cards)} :part="empty">
                 {msg(:no_cards)}
               </li>
             </ul>
             <div :if={lane.has_more == true and handled?(:load_more)} :part="more">
               <Pyro.Components.Button
                 label={msg(:load_more)}
                 size={:sm}
                 variant={:ghost}
                 icon="chevron-down"
                 :on-click={emit(:load_more, lane: lane.id)}
               />
             </div>
             """,
             args: [lane: @lane, name: :string]

    template ~PYRO"""
    <div role="region" aria-label={label} aria-busy={busy}>
      <span :if={handled?(:move_card) or handled?(:move_lane)} :part="help" id={id_of(:help)}>
        {msg(:reorder_help)}
      </span>
      <span
        :if={handled?(:move_card) or handled?(:move_lane)}
        :part="status"
        data-picked={msg(:reorder_picked, name: "{name}", position: "{position}", count: "{count}")}
        data-moved={msg(:reorder_moved, name: "{name}", position: "{position}", count: "{count}")}
        data-dropped={msg(:reorder_dropped, name: "{name}")}
        data-cancelled={msg(:reorder_cancelled, name: "{name}")}
      ></span>
      <div
        :part="lanes"
        data-rows={not Enum.empty?(rows) and ""}
        :on-focusout={controller(:blurred)}
      >
        <div :if={not Enum.empty?(rows)} :part="swimlanes">
          <div :part="columns">
            <div
              :for={lane <- lanes}
              :key={lane.id}
              :part="column"
              data-id={lane.id}
              data-decoration={lane.decoration}
              data-full={at_limit(lane.count || 0, lane.limit, false) and ""}
              data-over={at_limit(lane.count || 0, lane.limit, true) and ""}
            >
              <span :if={lane.decoration != nil} :part="column_decoration"></span>
              <span :part="column_title">{lane.label}</span>
              <span :if={lane.count != nil} :part="column_count" aria-hidden="true">
                {Integer.to_string(lane.count)}<span
                  :if={lane.limit != nil}
                  :part="column_limit"
                >{" / " <> Integer.to_string(lane.limit)}</span>
              </span>
              <span :if={lane.count != nil and lane.limit == nil} :sr-only>
                {msg(:cards, count: lane.count)}
              </span>
              <span :if={lane.count != nil and lane.limit != nil} :sr-only>
                {msg(:cards_limit, count: Integer.to_string(lane.count), limit: lane.limit)}
              </span>
            </div>
          </div>
          <section
            :for={row <- rows}
            :key={row.id}
            :part="row"
            data-id={row.id}
            aria-labelledby={id_of(:row) <> "-" <> row.id}
          >
            <header :part="row_head">
              <h2 :part="row_title" :tag={heading(level)} id={id_of(:row) <> "-" <> row.id}>
                {row.label}
              </h2>
              <span :part="row_count" aria-hidden="true">
                {Integer.to_string(
                  row.count || sum(Enum.map(row.lanes, fn l -> Enum.count(l.cards) end))
                )}
              </span>
              <span :sr-only>
                {msg(:cards,
                  count: row.count || sum(Enum.map(row.lanes, fn l -> Enum.count(l.cards) end))
                )}
              </span>
            </header>
            <div :part="row_lanes">
              <section
                :for={lane <- row.lanes}
                :key={lane.id}
                :part="lane"
                data-id={lane.id}
                data-label={lane.label}
                data-row={row.id}
                aria-label={msg(:cell, lane: lane.label, row: row.label)}
                data-decoration={lane.decoration}
                data-full={at_limit(lane.count || Enum.count(lane.cards), lane.limit, false) and ""}
                data-over={at_limit(lane.count || Enum.count(lane.cards), lane.limit, true) and ""}
                data-remote={presence and
                  Enum.any?(remote_drops, fn d ->
                    d.group == lane.id and d.row == row.id and d.position == :last
                  end) and
                  "last"}
              >
                <.cards lane={lane} name={msg(:cell, lane: lane.label, row: row.label)} />
              </section>
            </div>
          </section>
          <div :if={handled?(:add_row)} :part="add_row">
            <Pyro.Components.Combobox
              :part="add_row_input"
              id={id_of(:add_row)}
              label={msg(:add_row)}
              placeholder={msg(:row_search)}
              options={row_options}
              selected={[]}
              :on-search={emit(:row_search, text: detail(:text))}
              :on-change={emit(:add_row,
                value: List.first(Enum.map(detail(:value), & &1.value)),
                label: List.first(Enum.map(detail(:value), & &1.label))
              )}
            />
          </div>
        </div>
        <div :else :part="board">
          <section
            :for={lane <- lanes}
            :key={lane.id}
            :part="lane"
            data-id={lane.id}
            data-label={lane.label}
            aria-labelledby={id_of(:lanes) <> "-" <> lane.id}
            data-decoration={lane.decoration}
            data-full={at_limit(lane.count || Enum.count(lane.cards), lane.limit, false) and ""}
            data-over={at_limit(lane.count || Enum.count(lane.cards), lane.limit, true) and ""}
            data-movable={handled?(:move_lane) and lane.movable != false and ""}
            data-moving={presence and Enum.any?(moving_lanes, fn mv -> mv.id == lane.id end) and ""}
            data-remote={presence and
              Enum.any?(remote_drops, fn d -> d.group == lane.id and d.position == :last end) and
              "last"}
            data-remote-lane={if presence and
                                   Enum.any?(remote_lane_drops, fn d ->
                                     d.target == lane.id and d.position == :before
                                   end),
                                 do: "before",
                                 else:
                                   if(
                                     presence and
                                       Enum.any?(remote_lane_drops, fn d ->
                                         d.target == lane.id and d.position == :after
                                       end),
                                     do: "after",
                                     else: nil
                                   )}
          >
            <header :part="lane_head">
              <span
                :for={mv <- Enum.filter(moving_lanes, fn mv -> presence and mv.id == lane.id end)}
                :key={mv.user.id}
                :part="lane_mover"
                title={mv.user.name}
              >
                <span :part="lane_mover_initials">{mv.user.initials}</span>
                <span :if={moving_label != nil and moving_label != ""} :part="lane_mover_label">
                  {moving_label}
                </span>
              </span>
              <span :if={lane.decoration != nil} :part="decoration"></span>
              <button
                :if={handled?(:move_lane) and lane.movable != false}
                :part="lane_handle"
                type="button"
                aria-label={msg(:move_lane, label: lane.label)}
                aria-describedby={id_of(:help)}
                aria-disabled={presence and Enum.any?(moving_lanes, fn mv -> mv.id == lane.id end) and
                  "true"}
                title={msg(:drag)}
              >
                <Pyro.Components.Icon name="grip" size={:sm} />
              </button>
              <h2
                :part="lane_title"
                :tag={heading(level)}
                id={id_of(:lanes) <> "-" <> lane.id}
                hidden={lane.editing == true and handled?(:rename_lane)}
              >
                {lane.label}
              </h2>
              <input
                :if={lane.editing == true and handled?(:rename_lane)}
                :part="rename"
                :concept={field(:standard, nil, :sm)}
                type="text"
                value={lane.label}
                data-rename={lane.id}
                data-label={lane.label}
                aria-label={msg(:rename, label: lane.label)}
                :keys="
                  Enter  -> controller(:renamed)  # Rename the lane
                  Escape -> emit(:cancel_rename)  # Cancel
                "
              />
              <span :part="count" aria-hidden="true">
                {Integer.to_string(lane.count || Enum.count(lane.cards))}<span
                  :if={lane.limit != nil}
                  :part="limit"
                >{" / " <> Integer.to_string(lane.limit)}</span>
              </span>
              <span :if={lane.limit == nil} :sr-only>
                {msg(:cards, count: lane.count || Enum.count(lane.cards))}
              </span>
              <span :if={lane.limit != nil} :sr-only>
                {msg(:cards_limit,
                  count: Integer.to_string(lane.count || Enum.count(lane.cards)),
                  limit: lane.limit
                )}
              </span>
              <div
                :if={not Enum.empty?(lane.menu || []) or
                  (handled?(:move_lane) and lane.movable != false)}
                :part="lane_menu"
                data-no-activate
              >
                <Pyro.Components.Menu
                  id={id_of(:lane_menu) <> "-" <> lane.id}
                  icon_only
                  size={:sm}
                  label={msg(:lane_actions, label: lane.label)}
                  :on-select={cond do
                    detail(:id) == "move-lane-before" ->
                      emit(:move_lane,
                        id: lane.id,
                        target: neighbor(Enum.map(lanes, fn l -> l.id end), lane.id, false),
                        position: :before
                      )

                    detail(:id) == "move-lane-after" ->
                      emit(:move_lane,
                        id: lane.id,
                        target: neighbor(Enum.map(lanes, fn l -> l.id end), lane.id, true),
                        position: :after
                      )

                    true ->
                      emit(:lane_menu, lane: lane.id, item: detail(:id))
                  end}
                >
                  <Pyro.Components.MenuItem
                    :for={entry <- lane.menu || []}
                    :key={entry.id}
                    value={entry.id}
                    icon={entry.icon}
                    danger={entry.danger == true}
                    disabled={entry.disabled == true}
                    href={entry.href}
                  >
                    {entry.label}
                  </Pyro.Components.MenuItem>
                  <Pyro.Components.MenuItem
                    :if={handled?(:move_lane) and lane.movable != false}
                    value="move-lane-before"
                    icon="chevron-left"
                    disabled={at_edge(
                      Enum.map(Enum.filter(lanes, fn l -> l.movable != false end), fn l -> l.id end),
                      lane.id,
                      false
                    )}
                  >
                    {msg(:move_left)}
                  </Pyro.Components.MenuItem>
                  <Pyro.Components.MenuItem
                    :if={handled?(:move_lane) and lane.movable != false}
                    value="move-lane-after"
                    icon="chevron-right"
                    disabled={at_edge(
                      Enum.map(Enum.filter(lanes, fn l -> l.movable != false end), fn l -> l.id end),
                      lane.id,
                      true
                    )}
                  >
                    {msg(:move_right)}
                  </Pyro.Components.MenuItem>
                </Pyro.Components.Menu>
              </div>
            </header>
            <.cards lane={lane} name={lane.label} />
          </section>
          <div :if={handled?(:add_lane) and Enum.empty?(rows)} :part="add">
            <button
              :part="add_button"
              :concept={control(:ghost, nil, :md)}
              type="button"
              hidden={adding}
              :on-click={open_add()}
            >
              <Pyro.Components.Icon name="plus" size={:sm} />
              {msg(:add_lane)}
            </button>
            <form
              :part="add_form"
              hidden={not adding}
              :on-submit={submit_add()}
              :keys="Escape -> close_add()  # Cancel"
            >
              <input
                :part="add_input"
                :concept={field(:standard, nil, :sm)}
                type="text"
                name="name"
                placeholder={msg(:lane_name)}
                aria-label={msg(:new_lane_name)}
              />
              <div :part="add_actions">
                <button :part="add_confirm" :concept={control(:solid, :confirm, :sm)} type="submit">
                  {msg(:add)}
                </button>
                <button
                  :part="add_cancel"
                  :concept={control(:ghost, nil, :sm)}
                  type="button"
                  :on-click={close_add()}
                >
                  {msg(:cancel)}
                </button>
              </div>
            </form>
          </div>
        </div>
      </div>
      <div :if={busy} :part="busy" aria-hidden="true">
        <span :part="busy_bar"></span>
      </div>
    </div>
    """

    style ~CSS"""
    :host {
      position: relative;
      display: block;
      min-inline-size: 0;
      color: --color(neutral, contrast);
    }

    [part~="help"], [part~="status"] {
      position: absolute;
      inline-size: 1px;
      block-size: 1px;
      margin: -1px;
      padding: 0;
      overflow: hidden;
      clip-path: inset(50%);
      white-space: nowrap;
    }

    [part~="busy"] {
      position: absolute;
      inset-block-start: 0;
      inset-inline: 0;
      block-size: --border-width(strong);
      overflow: hidden;
      border-radius: --radius(pill);
      pointer-events: none;
    }

    [part~="busy-bar"] {
      position: absolute;
      inset-block: 0;
      inline-size: 30%;
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      animation: kanban-board-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes kanban-board-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    [part~="lanes"] {
      display: flex;
      gap: --space(4);
      align-items: flex-start;
      padding-block: --space(1) --space(4);
      padding-inline: --space(1);
      overflow-x: auto;
      scroll-snap-type: x proximity;
      scroll-padding-inline: --space(1);
    }

    [part~="lane"] {
      position: relative;
      display: flex;
      flex: 0 0 --width(lane);
      flex-direction: column;
      inline-size: --width(lane);
      max-block-size: calc(100dvh - --space(16));
      scroll-snap-align: start;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
      background-color: --color(neutral, subtle);
    }

    /* The lanes without rows: the lanes' container lays them out. */
    [part~="board"] {
      display: contents;
    }

    /* Swimlanes: the heads of the columns, then a row for each value of
       another field, each with its own lanes under the heads. */
    [part~="lanes"]:is([data-rows]) {
      scroll-snap-type: none;
    }

    [part~="swimlanes"] {
      display: flex;
      flex-direction: column;
      gap: --space(3);
    }

    [part~="columns"], [part~="row-lanes"] {
      display: flex;
      gap: --space(4);
    }

    [part~="column"] {
      position: relative;
      display: flex;
      flex: 0 0 --width(lane);
      gap: --space(2);
      align-items: center;
      inline-size: --width(lane);
      min-block-size: --size(control_lg);
      padding-inline: --space(3) --space(2);
      overflow: hidden;
      border-radius: --radius(container);
      background-color: --color(neutral, subtle);
    }

    [part~="column-decoration"] {
      position: absolute;
      inset-block-start: 0;
      inset-inline: 0;
      block-size: calc(--border-width(strong) * 2);
    }

    [part~="column"]:is([data-decoration="neutral"]) [part~="column-decoration"] {
      background-color: --color(neutral, accent);
    }

    [part~="column"]:is([data-decoration="info"]) [part~="column-decoration"] {
      background-color: --color(info, accent);
    }

    [part~="column"]:is([data-decoration="success"]) [part~="column-decoration"] {
      background-color: --color(success, accent);
    }

    [part~="column"]:is([data-decoration="warning"]) [part~="column-decoration"] {
      background-color: --color(warning, accent);
    }

    [part~="column"]:is([data-decoration="danger"]) [part~="column-decoration"] {
      background-color: --color(danger, accent);
    }

    [part~="column-title"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      overflow: hidden;
      font-weight: --font-weight(strong);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="column-count"], [part~="row-count"] {
      flex: none;
      min-inline-size: --size(icon_lg);
      padding-inline: --space(2);
      border-radius: --radius(pill);
      background-color: --color(neutral, hover);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      font-variant-numeric: tabular-nums;
      line-height: --size(icon_lg);
      text-align: center;
    }

    [part~="column"]:is([data-full]) [part~="column-count"] {
      background-color: --color(warning, subtle);
      color: --color(warning, contrast);
    }

    [part~="column"]:is([data-over]) [part~="column-count"] {
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    [part~="row"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
    }

    [part~="row-head"] {
      position: sticky;
      inset-inline-start: 0;
      display: flex;
      gap: --space(2);
      align-items: center;
      inline-size: max-content;
      padding-inline: --space(1);
    }

    [part~="row-title"] {
      margin: 0;
      font-size: --font-size(body);
      font-weight: --font-weight(strong);
    }

    /* A lane of a row: its column's head names it, so it has none. */
    [part~="row-lanes"] [part~="lane"] {
      max-block-size: none;
    }

    [part~="lane-head"] {
      position: relative;
      display: flex;
      gap: --space(2);
      align-items: center;
      min-block-size: --size(control_lg);
      padding-block: --space(2);
      padding-inline: --space(3) --space(2);
    }

    /* The decoration: a bar along the top of the lane, in its status color. */
    [part~="decoration"] {
      position: absolute;
      inset-block-start: 0;
      inset-inline: 0;
      block-size: calc(--border-width(strong) * 2);
      border-start-start-radius: --radius(container);
      border-start-end-radius: --radius(container);
    }

    [part~="lane"]:is([data-decoration="neutral"]) [part~="decoration"] {
      background-color: --color(neutral, accent);
    }

    [part~="lane"]:is([data-decoration="info"]) [part~="decoration"] {
      background-color: --color(info, accent);
    }

    [part~="lane"]:is([data-decoration="success"]) [part~="decoration"] {
      background-color: --color(success, accent);
    }

    [part~="lane"]:is([data-decoration="warning"]) [part~="decoration"] {
      background-color: --color(warning, accent);
    }

    [part~="lane"]:is([data-decoration="danger"]) [part~="decoration"] {
      background-color: --color(danger, accent);
    }

    /* A lane that moves is dragged by its header (`drag :lane_head`), or
       moved with the keyboard from its grip. */
    [part~="lane"]:is([data-movable]) > [part~="lane-head"] {
      cursor: grab;
      user-select: none;
    }

    [part~="lane"]:is([data-dragging]) > [part~="lane-head"] {
      cursor: grabbing;
    }

    [part~="lane"]:is([data-picked]) {
      z-index: --z(raised);
      border-color: --color(primary, accent);
    }

    [part~="lane"]:is([data-dragging], [data-pending]) {
      opacity: 0.4;
    }

    /* The drop line of a lane sits in the gap beside it. */
    [part~="lane"]:is([data-drop="before"])::before, [part~="lane"]:is([data-drop="after"])::after {
      position: absolute;
      inset-block: 0;
      inline-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      content: "";
      pointer-events: none;
    }

    [part~="lane"]:is([data-drop="before"])::before {
      inset-inline-start: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    [part~="lane"]:is([data-drop="after"])::after {
      inset-inline-end: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    [part~="lane-handle"] {
      display: inline-grid;
      flex: none;
      place-items: center;
      inline-size: --size(control_sm);
      block-size: --size(control_sm);
      margin-inline-start: calc(-1 * --space(2));
      padding: 0;
      border: 0;
      border-radius: --radius(control);
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast_muted);
      cursor: grab;
      touch-action: none;

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="lane-handle"]:is([aria-pressed="true"]) {
      cursor: grabbing;
    }

    [part~="lane-title"] {
      flex: 1 1 auto;
      min-inline-size: 0;
      margin: 0;
      overflow: hidden;
      font-size: --font-size(body);
      font-weight: --font-weight(strong);
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="count"] {
      flex: none;
      min-inline-size: --size(icon_lg);
      padding-block: 0;
      padding-inline: --space(2);
      border-radius: --radius(pill);
      background-color: --color(neutral, hover);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      font-variant-numeric: tabular-nums;
      line-height: --size(icon_lg);
      text-align: center;
    }

    /* A lane at its limit takes no more cards; one over it is marked. */
    [part~="lane"]:is([data-full]) [part~="count"] {
      background-color: --color(warning, subtle);
      color: --color(warning, contrast);
    }

    [part~="lane"]:is([data-over]) [part~="count"] {
      background-color: --color(danger, subtle);
      color: --color(danger, contrast);
    }

    [part~="lane-menu"] {
      display: flex;
      flex: none;
      margin-inline-start: auto;
    }

    [part~="rename"] {
      flex: 1 1 auto;
      min-inline-size: 0;
    }

    [part~="cards"] {
      position: relative;
      display: flex;
      flex: 1 1 auto;
      flex-direction: column;
      gap: --space(4);
      min-block-size: --size(control_lg);
      margin: 0;
      padding-block: --space(3) --space(2);
      padding-inline: --space(2);
      overflow-y: auto;
    }

    :host([data-busy]) [part~="cards"] {
      opacity: 0.85;
    }

    [part~="lane"]:is([data-drop="last"]) [part~="cards"] {
      box-shadow: inset 0 calc(-1 * --border-width(strong)) 0 --color(primary, accent);
    }

    /* Another user's card would drop at the lane's end. */
    [part~="lane"]:is([data-remote="last"]) [part~="cards"] {
      box-shadow: inset 0 calc(-1 * --border-width(strong)) 0 --color(info, accent);
    }

    [part~="card"] {
      position: relative;
      display: flex;
      flex-direction: column;
      gap: --space(2);
      padding: --space(3);
      padding-inline-end: --space(8);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      outline: none;
      background-color: --color(neutral, surface);
      box-shadow: 0 1px 2px --color(neutral, hover);
      cursor: pointer;
      transition: border-color --duration(fast) --easing(standard), box-shadow --duration(base) --easing(standard), transform --duration(base) --easing(standard), opacity --duration(fast) --easing(standard);

      &:hover {
        border-color: --color(neutral, accent);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: 2px;
      }
    }

    /* A picked card is lifted over the cards after it. */
    /* A card that moves is dragged by its body (`drag: :item`); its text is
       not selected by the drag. */
    [part~="card"]:is([data-movable]) {
      cursor: grab;
      user-select: none;
    }

    [part~="card"]:is([data-dragging]) {
      cursor: grabbing;
    }

    /* The lift (`motion`) tilts it. */
    [part~="card"]:is([data-picked]) {
      z-index: --z(raised);
      border-color: --color(primary, accent);
    }

    [part~="card"]:is([data-dragging], [data-pending]) {
      opacity: 0.4;
      box-shadow: none;
      transform: none;
    }

    [part~="card"]:is([data-drop="before"])::before, [part~="card"]:is([data-drop="after"])::after {
      position: absolute;
      inset-inline: 0;
      block-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(primary, accent);
      content: "";
      pointer-events: none;
    }

    [part~="card"]:is([data-drop="before"])::before {
      inset-block-start: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    [part~="card"]:is([data-drop="after"])::after {
      inset-block-end: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    /* A ghost icon button that grabs (no control concept: it owns the cursor). */
    [part~="handle"] {
      position: absolute;
      inset-block-start: --space(2);
      inset-inline-end: --space(1);
      display: inline-grid;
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

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="handle"]:is([aria-pressed="true"]) {
      cursor: grabbing;
    }

    /* Other users: a dashed card they move, with their initials, and the
       line where it would drop. */
    [part~="card"]:is([data-moving]) {
      border-style: dashed;
      border-color: --color(info, accent);
    }

    [part~="lane"]:is([data-moving]) {
      outline: dashed --border-width(strong) --color(info, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    /* A card or a lane that another user moves stays where it is: no one
       else moves it until they drop it. */
    [part~="card"]:is([data-moving]), [part~="lane"]:is([data-moving]) > [part~="lane-head"], [part~="handle"]:is([aria-disabled="true"]), [part~="lane-handle"]:is([aria-disabled="true"]) {
      cursor: not-allowed;
    }

    /* Another user's lane would drop before or after this lane: a line in
       the gap beside it. */
    [part~="lane"]:is([data-remote-lane="before"])::before, [part~="lane"]:is([data-remote-lane="after"])::after {
      position: absolute;
      inset-block: 0;
      inline-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(info, accent);
      content: "";
      pointer-events: none;
    }

    [part~="lane"]:is([data-remote-lane="before"])::before {
      inset-inline-start: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    [part~="lane"]:is([data-remote-lane="after"])::after {
      inset-inline-end: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    /* The mover of a lane: in its header, before the title (the lanes
       scroll, so nothing may stick out above them). */
    [part~="lane-head"] > [part~="lane-mover"] {
      position: static;
      flex: none;
    }

    /* The mover's badge: the initials, and with `moving_label` its text
       beside them (a pill). */
    [part~="mover"], [part~="lane-mover"] {
      position: absolute;
      inset-block-start: calc(-1 * --space(3));
      inset-inline-start: --space(2);
      display: inline-flex;
      align-items: center;
      min-inline-size: --size(avatar_sm);
      block-size: --size(avatar_sm);
      border-radius: --radius(pill);
      background-color: --color(info, subtle);
      color: --color(info, contrast);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      white-space: nowrap;
    }

    [part~="mover-initials"], [part~="lane-mover-initials"] {
      display: inline-grid;
      place-items: center;
      inline-size: --size(avatar_sm);
      block-size: --size(avatar_sm);
    }

    [part~="mover-label"], [part~="lane-mover-label"] {
      padding-inline: --space(1) --space(2);
    }

    [part~="card"]:is([data-remote="before"])::before, [part~="card"]:is([data-remote="after"])::after {
      position: absolute;
      inset-inline: 0;
      block-size: --border-width(strong);
      border-radius: --radius(pill);
      background-color: --color(info, accent);
      content: "";
      pointer-events: none;
    }

    [part~="card"]:is([data-remote="before"])::before {
      inset-block-start: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    [part~="card"]:is([data-remote="after"])::after {
      inset-block-end: calc(-1 * --space(2) - --border-width(strong) / 2 - --border-width(control));
    }

    [part~="card-content"] {
      min-inline-size: 0;
      overflow-wrap: anywhere;
      font-size: --font-size(small);
    }

    [part~="card-meta"] {
      display: flex;
      gap: --space(2);
      align-items: center;
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
    }

    [part~="card-menu"] {
      position: absolute;
      inset-block-end: --space(2);
      inset-inline-end: --space(1);
    }

    [part~="skeleton"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      padding: --space(3);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    [part~="skeleton-line"], [part~="skeleton-line-short"] {
      display: block;
      block-size: --space(3);
      border-radius: --radius(pill);
      background-color: --color(neutral, hover);
    }

    [part~="skeleton-line-short"] {
      inline-size: 60%;
    }

    [part~="empty"] {
      padding: --space(3);
      border: dashed --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
      text-align: center;
    }

    [part~="more"] {
      display: flex;
      justify-content: center;
      padding: --space(2);
    }

    [part~="add"] {
      flex: 0 0 --width(lane);
    }

    [part~="add-row"] {
      position: sticky;
      inset-inline-start: 0;
      inline-size: --width(lane);
      padding-inline: --space(1);
    }

    [part~="add-form"] {
      display: flex;
      flex-direction: column;
      gap: --space(2);
      padding: --space(3);
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(container);
      background-color: --color(neutral, subtle);
    }

    [part~="add-actions"] {
      display: flex;
      gap: --space(2);
    }
    """

    messages do
      message :reorder_picked,
              "{$name}, position {$position} of {$count}. Picked up. Use the arrow keys to move, Space or Enter to drop, Escape to cancel.",
              doc: "The status after a card or a lane is picked up."

      message :reorder_moved, "{$name}, position {$position} of {$count}. Moved.",
        doc: "The status after a move."

      message :reorder_dropped, "{$name}. Dropped, not moved.",
        doc: "The status after a drop at the same place."

      message :reorder_cancelled, "{$name}. Move cancelled.",
        doc: "The status after a move is cancelled."

      message :reorder_help,
              "Drag, or press Space or Enter to pick up, the arrow keys to move, Space or Enter to drop, Escape to cancel.",
              doc: "How to move a card, for assistive technology."

      message :cards,
              ".match {$count :integer}\none {{{$count} card}}\n* {{{$count} cards}}",
              doc: "The number of cards of a lane, for assistive technology."

      message :cards_limit,
              ".match {$limit :integer}\none {{{$count} of {$limit} card}}\n* {{{$count} of {$limit} cards}}",
              doc:
                "The number of cards of a lane with a limit, against it, for assistive technology."

      message :no_cards, "No cards", doc: "The text of an empty lane."

      message :cell, "{$lane}, {$row}",
        doc: "The accessible name of a lane in a swimlane: the lane's label and the row's."

      message :load_more, "Load more", doc: "The button that loads more cards of a lane."
      message :add_lane, "Add lane", doc: "The button that adds a lane."
      message :add_row, "Add row", doc: "The label of the search that adds a row."
      message :row_search, "Search", doc: "The placeholder of that search."
      message :lane_name, "Lane name", doc: "The placeholder of the name of a new lane."
      message :new_lane_name, "Name of the new lane", doc: "The accessible name of that input."
      message :add, "Add", doc: "The button that adds the new lane."
      message :cancel, "Cancel", doc: "The button that closes the new lane form."
      message :rename, "Rename {$label}", doc: "The accessible name of a lane's name input."
      message :move, "Move {$label}", doc: "The accessible name of the handle of a card."
      message :move_lane, "Move lane {$label}", doc: "The accessible name of the grip of a lane."
      message :drag, "Drag to move", doc: "The tooltip of the handle of a card."
      message :card_actions, "Actions for {$label}", doc: "The menu of a card."
      message :lane_actions, "Actions for lane {$label}", doc: "The menu of a lane."
      message :move_left, "Move left", doc: "The lane menu's item that moves the lane earlier."
      message :move_right, "Move right", doc: "The lane menu's item that moves the lane later."
    end

    stories do
      story :default do
        props label: "Brew days",
              lanes: [
                %{
                  id: "todo",
                  label: "To do",
                  decoration: :info,
                  cards: [
                    %{id: "c1", label: "Order malt"},
                    %{
                      id: "c2",
                      label: "Clean tank 2",
                      menu: [
                        %{id: "edit", label: "Edit"},
                        %{id: "drop", label: "Remove", danger: true}
                      ]
                    }
                  ]
                },
                %{id: "doing", label: "Doing", cards: [%{id: "c3", label: "Mash in"}]},
                %{id: "done", label: "Done", decoration: :success, movable: false, cards: []}
              ]

        handles [:activate, :move_card, :move_lane, :card_menu, :lane_menu]
        part :handle
        part :lane_handle
        part :decoration
        text :empty, "No cards"
        text :card_content, "Order malt"
      end

      # Other users move cards: Ada moves Mash in, which would drop after
      # Order malt.
      story :presence do
        props label: "Brew days",
              presence: true,
              moving: [%{id: "c3", user: %{id: "u1", name: "Ada", initials: "A"}}],
              remote_drops: [
                %{
                  id: "c3",
                  target: "c1",
                  position: :after,
                  group: "todo",
                  user: %{id: "u1", name: "Ada", initials: "A"}
                }
              ],
              lanes: [
                %{id: "todo", label: "To do", cards: [%{id: "c1", label: "Order malt"}]},
                %{id: "doing", label: "Doing", cards: [%{id: "c3", label: "Mash in"}]}
              ]

        handles [:move_card, :pick_up, :put_down, :drop_target]
        text :mover, "A"
        no_part :mover_label
      end

      # The same with `moving_label`: the badge shows it beside the initials.
      story :presence_label do
        props label: "Brew days",
              presence: true,
              moving_label: "Moving",
              moving: [%{id: "c3", user: %{id: "u1", name: "Ada", initials: "A"}}],
              lanes: [
                %{id: "todo", label: "To do", cards: [%{id: "c1", label: "Order malt"}]},
                %{id: "doing", label: "Doing", cards: [%{id: "c3", label: "Mash in"}]}
              ]

        handles [:move_card, :pick_up, :put_down, :drop_target]
        text :mover_initials, "A"
        text :mover_label, "Moving"
      end

      # The same moves with presence off: nothing of them shows.
      story :presence_off do
        props label: "Brew days",
              moving: [%{id: "c3", user: %{id: "u1", name: "Ada", initials: "A"}}],
              lanes: [
                %{id: "todo", label: "To do", cards: [%{id: "c1", label: "Order malt"}]},
                %{id: "doing", label: "Doing", cards: [%{id: "c3", label: "Mash in"}]}
              ]

        handles [:move_card, :pick_up, :put_down, :drop_target]
        no_part :mover
      end

      # Another user moves a lane: Ada moves Doing, which would drop before
      # To do.
      story :presence_lane do
        props label: "Brew days",
              presence: true,
              moving_label: "Moving",
              moving_lanes: [%{id: "doing", user: %{id: "u1", name: "Ada", initials: "A"}}],
              remote_lane_drops: [
                %{
                  id: "doing",
                  target: "todo",
                  position: :before,
                  user: %{id: "u1", name: "Ada", initials: "A"}
                }
              ],
              lanes: [
                %{id: "todo", label: "To do", cards: [%{id: "c1", label: "Order malt"}]},
                %{id: "doing", label: "Doing", cards: [%{id: "c3", label: "Mash in"}]}
              ]

        handles [:move_card, :move_lane, :pick_up_lane, :put_down_lane, :drop_target_lane]
        text :lane_mover_initials, "A"
        text :lane_mover_label, "Moving"
      end

      # A lane that is not movable at the start ("No lane"): nothing moves
      # before it, so To do's Move left is disabled.
      story :fixed_lane do
        props label: "Brew days",
              lanes: [
                %{id: "none", label: "No lane", movable: false, cards: []},
                %{id: "todo", label: "To do", cards: [%{id: "c1", label: "Order malt"}]}
              ]

        handles [:move_card, :move_lane, :lane_menu]
        part :lane_handle
      end

      story :loading do
        props label: "Brew days",
              lanes: [
                %{id: "todo", label: "To do", loading: true, cards: []},
                %{
                  id: "done",
                  label: "Done",
                  has_more: true,
                  count: 40,
                  cards: [%{id: "c1", label: "Bottle B-041"}]
                }
              ]

        handles [:load_more]
        part :skeleton
        part :more
        text :count, "0"
      end

      # Work-in-progress limits: Doing is full (1 of 1), Review over its
      # limit (2 of 1), To do has room.
      story :limits do
        props label: "Brew days",
              lanes: [
                %{
                  id: "todo",
                  label: "To do",
                  limit: 3,
                  cards: [%{id: "c1", label: "Order malt"}]
                },
                %{id: "doing", label: "Doing", limit: 1, cards: [%{id: "c3", label: "Mash in"}]},
                %{
                  id: "review",
                  label: "Review",
                  limit: 1,
                  cards: [%{id: "c4", label: "Taste"}, %{id: "c5", label: "Label"}]
                },
                %{id: "done", label: "Done", cards: []}
              ]

        handles [:move_card]
        part :limit
        text :limit, "/ 3"
      end

      # Swimlanes: the lanes as columns, a row for each brewer. Doing is
      # full (2 of 2 across the rows).
      story :rows do
        props label: "Cellar tasks",
              lanes: [
                %{id: "todo", label: "To do", count: 1},
                %{id: "doing", label: "Doing", count: 2, limit: 2, decoration: :info},
                %{id: "done", label: "Done", count: 0}
              ],
              rows: [
                %{
                  id: "ana",
                  label: "Ana",
                  lanes: [
                    %{
                      id: "todo",
                      label: "To do",
                      count: 1,
                      cards: [%{id: "c1", label: "Dry hop"}]
                    },
                    %{
                      id: "doing",
                      label: "Doing",
                      count: 2,
                      limit: 2,
                      cards: [%{id: "c2", label: "Rack"}]
                    },
                    %{id: "done", label: "Done", count: 0, cards: []}
                  ]
                },
                %{
                  id: "ben",
                  label: "Ben",
                  lanes: [
                    %{id: "todo", label: "To do", count: 1, cards: []},
                    %{
                      id: "doing",
                      label: "Doing",
                      count: 2,
                      limit: 2,
                      cards: [%{id: "c3", label: "Clean tank"}]
                    },
                    %{id: "done", label: "Done", count: 0, cards: []}
                  ]
                }
              ],
              row_options: [%{value: "cara", label: "Cara"}]

        handles [:activate, :move_card, :move_lane, :add_lane, :add_row, :row_search]
        part :row
        part :add_row
        part :row_title
        part :column
        no_part :lane_handle
        no_part :add
        text :row_title, "Ana"
      end

      story :add_and_rename do
        props label: "Brew days",
              lanes: [%{id: "todo", label: "To do", editing: true, cards: []}]

        handles [:add_lane, :rename_lane, :cancel_rename]
        part :rename
        part :add_button
      end

      # The slots get each card, with the caller's own fields.
      story :slots do
        props label: "Brew days",
              lanes: [
                %{
                  id: "todo",
                  label: "To do",
                  cards: [%{id: "c1", label: "Order malt", owner: "Ada"}]
                }
              ]

        slots content: [{:arg, :label}], meta: ["@", {:arg, :owner}]
        text :card_meta, "@Ada"
      end

      story :german do
        locale "de"

        props label: "Brautage",
              lanes: [
                %{id: "todo", label: "Zu tun", cards: []},
                %{
                  id: "done",
                  label: "Fertig",
                  has_more: true,
                  cards: [%{id: "c1", label: "Abfüllen"}]
                }
              ]

        handles [:load_more, :add_lane]
        text :empty, "Keine Karten"
      end
    end

    conformance do
      behavior "the arrows move between the cards; Enter opens one" do
        story :default
        focus label: "Order malt"
        press "ArrowDown"
        focused label: "Clean tank 2"
        press "ArrowRight"
        focused label: "Mash in"
        press "Enter"
        emitted :activate, id: "c3"
      end

      behavior "a handle moves a card to the next lane with the keyboard" do
        story :default
        focus label: "Move Order malt"
        press " "
        press "ArrowRight"
        press " "
        emitted :move_card, id: "c1", target: "c3", position: "after", group: "doing"
      end

      behavior "a full lane takes no card from another lane; the keyboard passes over it" do
        story :limits
        focus label: "Move Order malt"
        press " "
        # Doing and Review are full: the next lane that takes it is Done.
        press "ArrowRight"
        press " "
        emitted :move_card, id: "c1", target: nil, position: "last", group: "done"
      end

      behavior "a pick-up lifts the card until it is put down" do
        story :default
        focus label: "Move Order malt"
        press " "
        attrs label: "Order malt", data_lifted: true, data_picked: true
        press "Escape"
        attrs label: "Order malt", data_lifted: nil, data_picked: nil
      end

      behavior "a lane moves with its grip and the keyboard" do
        story :default
        # Doing is the last lane that moves: Done (not movable) stays last.
        attrs text: "Move right", aria_disabled: "true"
        focus label: "Move lane To do"
        press " "
        attrs label: "Move lane To do", aria_pressed: "true"
        press "ArrowRight"
        press " "
        emitted :move_lane, id: "todo", target: "doing", position: "after"
      end

      behavior "Move right in a lane's menu moves the lane" do
        story :default
        # Down opens the menu on its first item, Move left (disabled: To do
        # is the first lane).
        focus label: "Actions for lane To do"
        press "ArrowDown"
        # The menu focuses its first item when it has opened.
        wait 100
        press "ArrowDown"
        press "Enter"
        emitted :move_lane, id: "todo", target: "doing", position: "after"
      end

      behavior "a lane does not move past a lane that is not movable at the edge" do
        story :fixed_lane
        attrs text: "Move left", aria_disabled: "true"
        focus label: "Move lane To do"
        press " "
        press "ArrowLeft"
        press "ArrowLeft"
        press " "
        not_emitted :move_lane
      end

      behavior "a card that another user moved flashes" do
        story :default
        attrs label: "Order malt", data_flash: nil
        set_props moved: [%{id: "c1", at: 1}]
        attrs label: "Order malt", data_flash: true
        attrs label: "Order malt", data_flash: nil
        set_props moved: [%{id: "c1", at: 2}]
        attrs label: "Order malt", data_flash: true
      end

      behavior "a pick-up and a put-down go to the caller" do
        story :presence
        focus label: "Move Order malt"
        press " "
        emitted :pick_up, id: "c1"
        press "ArrowRight"
        emitted :drop_target, id: "c1", target: "c3", position: "after", group: "doing"
        press "Escape"
        emitted :put_down, id: "c1"
      end

      behavior "a lane's pick-up, drop place and put-down go to the caller" do
        story :presence_lane
        focus label: "Move lane To do"
        press " "
        emitted :pick_up_lane, id: "todo"
        press "ArrowRight"
        emitted :drop_target_lane, id: "todo", target: "doing", position: "after"
        press "Escape"
        emitted :put_down_lane, id: "todo"
      end

      behavior "another user's lane shows where it would drop" do
        story :presence_lane
        attrs part: :lane, where: [data_id: "todo"], data_remote_lane: "before"
        attrs part: :lane, where: [data_id: "doing"], data_moving: true, data_remote_lane: nil
      end

      behavior "a lane that another user moves does not move" do
        story :presence_lane
        attrs label: "Move lane Doing", aria_disabled: "true"
        focus label: "Move lane Doing"
        press " "
        not_emitted :pick_up_lane
        attrs label: "Move lane Doing", aria_pressed: nil
        press "ArrowLeft"
        press " "
        not_emitted :move_lane
      end

      behavior "a card that another user moves does not move, by the keyboard or the pointer" do
        story :presence
        attrs label: "Move Mash in", aria_disabled: "true"
        focus label: "Move Mash in"
        press " "
        not_emitted :pick_up
        press "ArrowLeft"
        press " "
        not_emitted :move_card
        drag label: "Mash in", to: [label: "To do"]
        attrs label: "Mash in", data_dragging: nil
        drop label: "To do"
        not_emitted :move_card
        not_emitted :pick_up
      end

      behavior "with presence off, a pick-up sends nothing to the caller" do
        story :presence_off
        focus label: "Move Order malt"
        press " "
        not_emitted :pick_up
        press "Escape"
        not_emitted :put_down
      end

      behavior "in rows, a card moves to a lane of another row" do
        story :rows
        attrs label: "Doing, Ben", data_full: true
        focus label: "Move Dry hop"
        press " "
        # Doing is full: the next lane that takes the card is Done of Ana's row.
        press "ArrowRight"
        press " "
        emitted :move_card, id: "c1", target: nil, position: "last", group: "done", row: "ana"
      end

      behavior "in rows, a card goes on into the same lane of the next row" do
        story :rows
        focus label: "Move Dry hop"
        press " "
        press "ArrowDown"
        press " "
        emitted :move_card, id: "c1", target: nil, position: "last", group: "todo", row: "ben"
      end

      behavior "in rows, a card of a full lane moves to the same lane of another row" do
        story :rows
        focus label: "Move Rack"
        press " "
        # Doing is full, but the move keeps the card in Doing: Ben's Doing takes it.
        press "ArrowDown"
        press " "
        emitted :move_card, id: "c2", target: "c3", position: "before", group: "doing", row: "ben"
      end

      behavior "in rows, Add row searches and adds the row chosen" do
        story :rows
        click part: :add_row_input
        press "C"
        emitted :row_search, text: "C"
        press "ArrowDown"
        press "Enter"
        emitted :add_row, value: "cara", label: "Cara"
      end

      behavior "in rows, the arrows reach the cards of every row" do
        story :rows
        focus label: "Dry hop"
        press "ArrowRight"
        focused label: "Rack"
        press "ArrowRight"
        focused label: "Clean tank"
      end

      behavior "Add lane opens a form that sends add_lane" do
        story :add_and_rename
        click part: :add_button
        focused part: :add_input
        press "B"
        press "Enter"
        emitted :add_lane, name: "B"
      end

      behavior "Enter renames a lane, Escape cancels" do
        story :add_and_rename
        focused part: :rename
        press "Escape"
        emitted :cancel_rename
      end
    end
  end
end
