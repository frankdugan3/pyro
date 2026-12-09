defmodule Pyro.Components.DataTable do
  @moduledoc "A data table, or a grid of cells with inline edits, with sort, columns, selection and reorder."
  use Pyro.Component, design: "design.json"

  @fields [
    id: :string,
    label: :string,
    selected: {:optional, :boolean},
    select_label: {:optional, :string},
    handle_label: {:optional, :string},
    editing: {:optional, {:list, :string}},
    revealed: {:optional, {:list, :string}},
    expanded: {:optional, :boolean},
    group: {:optional, :string}
  ]

  @row {:map, @fields, open: true}

  @summaries {:list, {:map, [column: :string, value: :string]}}

  component :data_table do
    propagate [
      :color,
      :cursor,
      :font,
      :font_family,
      :font_size,
      :font_weight,
      :font_variant_numeric,
      :letter_spacing,
      :line_height,
      :text_align,
      :text_transform,
      :white_space
    ]

    description "A data table, or a grid of cells with inline edits, with sort, columns, selection and reorder."

    guide """
    Use a data table for records with the same fields, such as the batches
    of a brewery. Each item of `rows` has an id and a label, and may be
    selected, have the labels of its checkbox and its drag handle, and
    `editing` (the ids of the columns whose cells show the editor). The
    columns are `col` entries, as in Phoenix's table: each has an id and a
    label, and may be sortable, sorted (`sort`, `sort_position`, `nils`),
    aligned, sized, clipped, editable and hidden; its content renders a
    cell and gets the row. In Solid, `col` is a list of objects, each with
    its content as `children`.

    A sortable header is a button that sends `sort`: Shift+click adds the
    column to the sort (`multiple`), Ctrl+click or Cmd+click moves the
    empty values (`toggle_nil`). A column is sortable only when someone
    handles `sort`.

    When someone handles `columns_change`, the last header has a Columns
    button. It opens a panel with a checkbox for each column. A checkbox
    sends `columns_change` with the shown ids, in order, and the hidden
    ids. A column's `show` tells if the user can hide it. With `:always`
    it always shows, with `:default` until the user hides it, and with
    `:optional` once the user shows it.

    With `hidden_columns`, the caller keeps the hidden ids: set it from
    the `hidden` of `columns_change`. Without it, a column hides when it
    is `hidden` or `:optional`. When someone handles `column_move`, each header
    and each line of the panel has a grip that moves the column, by a drag
    or with the keyboard, as a row's handle does; it sends `column_move`
    (as `move`), and the caller keeps the order in `column_order` (or orders
    its entries). The header, the cells, the group rows and the summaries
    follow it, and the columns slide to their new places.

    When someone handles `activate`, a click on a row or Enter sends it,
    and Up, Down, Home and End move between the rows. With `grid`, the
    table is an ARIA grid: the arrow keys, Home, End, Ctrl+Home, Ctrl+End,
    PageUp and PageDown move between the cells, and Enter or F2 on an
    editable cell (or a double click) sends `edit_cell`. The cells listed
    in `editing` show the `editor` slot, which gets the row and the column;
    the focus moves into it. Enter in the editor (not in a text area), or
    the focus leaving it, sends `commit_cell`, and Escape sends
    `cancel_cell`, each with the row and the column: save the value or
    drop it, and take the column out of the row's `editing`. The focus
    then goes back to the cell.

    A `masked` column hides its cells behind dots, as a masked Value does,
    for a sensitive value; when someone handles `reveal`, each masked cell
    has a Show button that sends it with the row and the column, and the
    caller adds the column to the row's `revealed`.

    With `groups`, the rows sit under the head of their group (a row's
    `group` is the group's id), in the order of `groups`; rows of no listed
    group come first. A head shows the group's label and count, and in each
    other column the group's summary of it (`summaries`). When someone
    handles `group_toggle`, the head is a toggle that sends it; the caller
    keeps the closed groups in `collapsed`. A column's `summary` is
    a text, such as a sum the caller formats, in a row under the rows.

    When someone handles `selection_toggle`, each row has a checkbox that
    sends it; when someone handles `selection_toggle_all`, the header has
    one that sends it. When someone handles `move`, each row has a drag
    handle that sends it, as in a List.
    """

    controller "data_table.ts",
      emits: [:sort, :edit_cell, :commit_cell, :cancel_cell, :columns_change, :move, :column_move]

    roving :rows do
      on :table
      items :row
      tab_stop true
      orientation :vertical
      wrap false
      activate :activate
    end

    roving :cells do
      on :table
      items [:handle_cell, :select_cell, :cell]
      tab_stop true
      layout :cells
      page 10
      activate :activate
    end

    reorder :rows do
      items :row
      handle :handle
      status :status
      emit :move
    end

    # A column moves by the grip of its header, along the row of headers.
    reorder :columns do
      items :th
      handle :column_handle
      axis :x
      status :status
      emit :column_move
    end

    # A column moves by its grip in the column panel, too.
    reorder :column_items do
      items :column_item
      handle :column_grip
      status :status
      emit :column_move
    end

    motion :rows do
      items :row
      slide
    end

    motion :columns do
      items :th
      within :scroll
      lift :raise
      slide
    end

    motion :column_items do
      items :column_item
      within :columns_list
      lift :raise
      slide
    end

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name of the table, its caption."

    # Whole: an expanded row renders a second table row below it, which a
    # LiveView stream (one element for each item) cannot hold.
    collection :rows do
      doc "The rows, in order. The slots get each row."
      shape @fields
      whole true
    end

    prop :grid, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, the table is an ARIA grid, with the arrow keys between the cells."

    prop :all_selected, :boolean,
      doc: "The checked state of the header checkbox. Without it, every row is selected."

    prop :some_selected, :boolean,
      doc: "The mixed state of the header checkbox. Without it, some row is selected."

    prop :more_matching, :boolean,
      default: false,
      doc:
        "More records match than the page shows: once every row is selected, a bar above the table offers to select all matching ones (`select_all_matching`)."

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
      doc: "When true, a bar shows that the rows refresh. The rows stay."

    prop :column_order, {:list, :string},
      default: [],
      doc:
        "The ids of the columns in the user's order, the caller's: set it from `column_move`. A column that it does not list keeps its place."

    prop :hidden_columns, {:list, :string},
      doc:
        "The ids of the hidden columns, the caller's. A column that `show`s `:always` shows. Without it, each column's `hidden` and `show` tell."

    prop :groups,
         {:list,
          {:map,
           [
             id: :string,
             label: :string,
             count: {:optional, :integer},
             summaries: {:optional, @summaries}
           ]}},
         default: [],
         doc:
           "The groups of the rows, in order: each heads the rows whose `group` is its id, with its label, its count and the summaries of its columns."

    prop :collapsed, {:list, :string},
      default: [],
      doc: "The ids of the closed groups, the caller's: their rows are hidden."

    slot :col,
      arg: @row,
      texts: [:label],
      entry: [
        id: :string,
        label: :string,
        sortable: {:optional, :boolean},
        sort: {:optional, {:enum, [:asc, :desc]}},
        sort_position: {:optional, :integer},
        nils: {:optional, {:enum, [:first, :last]}},
        align: {:optional, {:enum, [:start, :end, :center]}},
        size: {:optional, {:enum, [:code, :term, :name, :phrase, :prose]}},
        clip: {:optional, :boolean},
        editable: {:optional, :boolean},
        hidden: {:optional, :boolean},
        show: {:optional, {:enum, [:always, :default, :optional]}},
        masked: {:optional, :boolean},
        summary: {:optional, :string}
      ],
      doc: "A column: its header is `label`, and its content renders a cell, which gets the row."

    slot :header,
      arg: :string,
      doc: "The content of a column's header. It gets the column's id; the label without it."

    slot :new_row, doc: "A row above the rows, such as the inputs of a new record."

    slot :editor,
      arg: {:map, [row: @row, column: :string]},
      doc: "The editor of a cell in `editing`. It gets the row and the column's id."

    slot :row_meta,
      arg: @row,
      doc: "A decoration beside the first value of a row, such as avatars. It gets the row."

    slot :row_actions,
      arg: @row,
      doc: "The actions at the end of a row, such as a menu. It gets the row."

    slot :expansion,
      arg: @row,
      doc:
        "The details of an expanded row, in a row of its own below it, such as a related list. It gets the row."

    event :sort,
      detail: [column: :string, multiple: :boolean, toggle_nil: :boolean],
      doc:
        "The user pressed a sortable header. Shift adds to the sort; Ctrl or Cmd moves the empty values."

    event :activate, detail: [id: :string], doc: "The user opened a row."

    event :reveal,
      detail: [id: :string, column: :string],
      doc:
        "The user pressed Show on a masked cell: `id` is the row, `column` the column. Add the column to the row's `revealed`."

    event :edit_cell,
      detail: [id: :string, column: :string],
      doc: "The user started the edit of a cell: Enter or F2 in a grid, or a double click."

    event :commit_cell,
      detail: [id: :string, column: :string],
      doc:
        "The user ended the edit of a cell to keep it: Enter in its editor (not in a text area), or the focus left the editor. Save the value, and take the column out of the row's `editing`."

    event :cancel_cell,
      detail: [id: :string, column: :string],
      doc:
        "The user ended the edit of a cell to drop it: Escape in its editor. Take the column out of the row's `editing`; the value stays as it was."

    event :columns_change,
      detail: [ids: {:list, :string}, hidden: {:list, :string}],
      doc:
        "The user showed or hid a column. `ids` are the shown columns, in order, and `hidden` the hidden ones."

    event :column_move,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :last]}
      ],
      doc:
        "The user moved a column `before` or `after` the target column, by the grip of its header or in the column panel."

    event :selection_toggle,
      detail: [id: :string],
      doc: "The user checked or unchecked the checkbox of a row."

    event :selection_toggle_all, doc: "The user checked or unchecked the header checkbox."

    event :select_all_matching,
      doc:
        "The user chose to select every matching record, not only the page's. The caller selects them and sets `all_matching`."

    event :expand,
      detail: [id: :string, expanded: :boolean],
      doc:
        "The user opened (`expanded: true`) or closed the details of a row, by its toggle. The caller sets the row's `expanded`."

    event :group_toggle,
      detail: [id: :string],
      doc:
        "The user opened or closed a group by its toggle. The caller adds the id to `collapsed`, or removes it."

    event :move,
      detail: [
        id: :string,
        target: {:optional, :string},
        position: {:enum, [:before, :after, :last]}
      ],
      doc: "The user moved a row `before` or `after` the target row, or to the end (`last`)."

    event :reorder_enable,
      doc: "The user pressed the button of the note that turns the reorder on."

    helper :column_hidden do
      arg :id, :string
      arg :show, {:optional, {:enum, [:always, :default, :optional]}}
      arg :hidden, {:optional, :boolean}
      arg :hidden_columns, {:optional, {:list, :string}}
      returns :boolean

      doc "Whether a column is hidden: never when it shows `:always`; else by `hidden_columns`, or without it by its `hidden` and `:optional`."

      examples [
        {["abv", :optional, nil, nil], true},
        {["abv", :optional, nil, []], false},
        {["style", nil, nil, ["style"]], true},
        {["label", :always, true, ["label"]], false},
        {["style", :default, true, nil], true},
        {["style", nil, nil, nil], false}
      ]

      body do
        if show == :always,
          do: false,
          else:
            if(hidden_columns != nil,
              do: Enum.any?(hidden_columns, fn x -> x == id end),
              else: hidden == true or show == :optional
            )
      end
    end

    helper :summary_of do
      arg :summaries, {:optional, @summaries}
      arg :column, :string
      returns :string
      doc "The summary of a column in a group's summaries, or `\"\"`."

      examples [
        {[[%{column: "volume", value: "1,200"}], "volume"], "1,200"},
        {[[%{column: "volume", value: "1,200"}], "abv"], ""},
        {[nil, "volume"], ""}
      ]

      body do
        (Enum.find(summaries || [], fn s -> s.column == column end) ||
           %{column: column, value: ""}).value
      end
    end

    fragment :sort_state,
             ~PYRO"""
             <span :if={c.sort != nil} :sr-only>
               {if c.sort == :asc, do: msg(:ascending), else: msg(:descending)}
             </span>
             <span :if={c.sort != nil and sorted > 1} :sr-only>
               {msg(:sort_position, position: c.sort_position || 1)}
             </span>
             <span :if={c.nils != nil} :sr-only>
               {if c.nils == :first, do: msg(:nils_first), else: msg(:nils_last)}
             </span>
             """,
             args: [
               c:
                 {:map,
                  [
                    sort: {:optional, {:enum, [:asc, :desc]}},
                    sort_position: {:optional, :integer},
                    nils: {:optional, {:enum, [:first, :last]}}
                  ]},
               sorted: :integer
             ]

    # A row, and below it, when it is expanded, the row of its details.
    fragment :row_group,
             ~PYRO"""
             <tr
               :part="row"
               data-id={row.id}
               data-label={row.label}
               data-selected={row.selected == true and ""}
               data-expanded={row.expanded == true and slotted?(:expansion) and ""}
               aria-selected={if grid and handled?(:selection_toggle),
                 do: row.selected == true,
                 else: nil}
               tabindex={if handled?(:activate) and not grid, do: -1, else: nil}
             >
               <td
                 :if={handled?(:move)}
                 :part="handle_cell"
                 role={if grid, do: "gridcell", else: nil}
               >
                 <button
                   :part="handle"
                   type="button"
                   aria-label={row.handle_label || msg(:move, label: row.label)}
                   aria-describedby={id_of(:help)}
                   disabled={not reorder_enabled}
                   title={if reorder_enabled,
                     do: msg(:drag),
                     else: reorder_reason || msg(:reorder_off)}
                 >
                   <Pyro.Components.Icon name="grip" size={:sm} />
                 </button>
               </td>
               <td
                 :if={handled?(:selection_toggle)}
                 :part="select_cell"
                 role={if grid, do: "gridcell", else: nil}
               >
                 <input
                   :part="select"
                   type="checkbox"
                   checked={row.selected == true}
                   aria-label={row.select_label || msg(:select, label: row.label)}
                   :on-click={emit(:selection_toggle, id: row.id)}
                 />
               </td>
               <td
                 :for={{c, ci} <-
                   Enum.with_index(
                     Enum.filter(list_order(col, column_order), fn c ->
                       not column_hidden(c.id, c.show, c.hidden, hidden_columns)
                     end)
                   )}
                 :key={c.id}
                 :part="cell"
                 role={if grid, do: "gridcell", else: nil}
                 data-column={c.id}
                 data-align={c.align}
                 data-first={ci == 0 and ""}
                 data-clip={c.clip == true and ""}
                 data-editable={c.editable == true and grid and ""}
                 data-editing={Enum.any?(row.editing || [], &(&1 == c.id)) and ""}
                 :keys="F2.self | Enter.self when grid and c.editable == true and not Enum.any?(row.editing || [], &(&1 == c.id)) -> emit(:edit_cell, id: row.id, column: c.id)  # Edit the cell"
               >
                 <button
                   :if={ci == 0 and slotted?(:expansion) and handled?(:expand)}
                   :part="expand"
                   type="button"
                   aria-label={msg(:details, label: row.label)}
                   aria-expanded={row.expanded == true}
                   :on-click={emit(:expand, id: row.id, expanded: row.expanded != true)}
                 >
                   <Pyro.Components.Icon name="chevron-right" size={:sm} />
                 </button>

                 <div
                   :if={Enum.any?(row.editing || [], &(&1 == c.id))}
                   :part="editor"
                   :on-keydown={controller(:editor_key)}
                   :on-focusout={controller(:editor_left)}
                 >
                   <:slot name="editor" arg={%{row: row, column: c.id}}></:slot>
                 </div>
                 <div :else :part="value">
                   <span
                     :if={c.masked == true and not Enum.any?(row.revealed || [], &(&1 == c.id))}
                     :part="mask"
                   >
                     <span :part="dots" aria-hidden="true">••••••••</span>
                     <span :sr-only>{msg(:hidden)}</span>
                     <button
                       :if={handled?(:reveal)}
                       :part="reveal"
                       :concept={control(:ghost, nil, :sm)}
                       type="button"
                       :on-click={emit(:reveal, id: row.id, column: c.id)}
                     >
                       {msg(:show)}
                     </button>
                   </span>
                   <span :else :part="shown"><:slot name="col" entry={c} arg={row}></:slot></span>
                 </div>

                 <span :if={ci == 0 and slotted?(:row_meta)} :part="meta">
                   <:slot name="row_meta" arg={row}></:slot>
                 </span>
               </td>
               <td
                 :if={slotted?(:row_actions) or handled?(:columns_change)}
                 :part="actions_cell"
                 role={if grid, do: "gridcell", else: nil}
               >
                 <:slot name="row_actions" arg={row}></:slot>
               </td>
             </tr>
             <tr
               :if={row.expanded == true and slotted?(:expansion)}
               :part="expansion"
               data-for={row.id}
             >
               <td
                 :part="expansion_cell"
                 colspan={Enum.count(
                   Enum.filter(list_order(col, column_order), fn c ->
                     not column_hidden(c.id, c.show, c.hidden, hidden_columns)
                   end)
                 ) +
                   if(handled?(:move), do: 1, else: 0) +
                   if(handled?(:selection_toggle), do: 1, else: 0) +
                   if(slotted?(:row_actions) or handled?(:columns_change), do: 1, else: 0)}
               >
                 <:slot name="expansion" arg={row}></:slot>
               </td>
             </tr>
             """,
             args: [row: @row]

    # A group's head (none for the rows of no listed group) and its rows,
    # unless it is closed.
    fragment :group_rows,
             ~PYRO"""
             <tr
               :if={g.id != ""}
               :part="group_row"
               data-id={g.id}
               data-collapsed={Enum.any?(collapsed, fn x -> x == g.id end) and ""}
             >
               <td :if={handled?(:move)} :part="group_handle_cell"></td>
               <td :if={handled?(:selection_toggle)} :part="group_select_cell"></td>
               <td
                 :for={{c, ci} <-
                   Enum.with_index(
                     Enum.filter(list_order(col, column_order), fn c ->
                       not column_hidden(c.id, c.show, c.hidden, hidden_columns)
                     end)
                   )}
                 :key={c.id}
                 :part="group_cell"
                 role={if grid, do: "gridcell", else: nil}
                 data-column={c.id}
                 data-align={c.align}
                 data-first={ci == 0 and ""}
               >
                 <button
                   :if={ci == 0 and handled?(:group_toggle)}
                   :part="group_toggle"
                   type="button"
                   aria-expanded={not Enum.any?(collapsed, fn x -> x == g.id end)}
                   :on-click={emit(:group_toggle, id: g.id)}
                 >
                   <Pyro.Components.Icon :part="group_chevron" name="chevron-down" size={:sm} />
                   <span :part="group_label">
                     {if g.count != nil,
                       do: msg(:group_count, label: g.label, count: g.count),
                       else: g.label}
                   </span>
                 </button>
                 <span :if={ci == 0 and not handled?(:group_toggle)} :part="group_title">
                   {if g.count != nil,
                     do: msg(:group_count, label: g.label, count: g.count),
                     else: g.label}
                 </span>
                 <span :if={ci != 0} :part="group_summary">{summary_of(g.summaries, c.id)}</span>
               </td>
               <td :if={slotted?(:row_actions) or handled?(:columns_change)} :part="group_trail"></td>
             </tr>
             <.row_group
               :for={row <-
                 Enum.filter(rows, fn r ->
                   if g.id == "",
                     do: not Enum.any?(groups, fn x -> x.id == (r.group || "") end),
                     else:
                       (r.group || "") == g.id and
                         not Enum.any?(collapsed, fn x -> x == g.id end)
                 end)}
               :key={row.id}
               row={row}
             />
             """,
             args: [
               g:
                 {:map,
                  [
                    id: :string,
                    label: :string,
                    count: {:optional, :integer},
                    summaries: {:optional, @summaries}
                  ]}
             ]

    announce :status

    list_value :sort,
      slot: :col,
      fields: [:sort, :sort_position, :nils],
      event: :sort,
      doc: "The sort: each column's direction, position and nils."

    list_value :columns,
      prop: :hidden_columns,
      event: :columns_change,
      doc: "The hidden columns, by id."

    list_value :column_order,
      prop: :column_order,
      event: :column_move,
      doc: "The order of the columns, by id."

    list_value :selection,
      prop: :rows,
      fields: [:selected],
      event: :selection_toggle,
      events: [:selection_toggle_all, :select_all_matching],
      doc: "The selected rows."

    template ~PYRO"""
    <div>
      <div
        :if={handled?(:select_all_matching) and
          (all_matching or
             (more_matching and
                (all_selected == true or
                   (all_selected == nil and not Enum.empty?(rows) and
                      Enum.all?(rows, &(&1.selected == true))))))}
        :part="selection"
      >
        <span :if={all_matching} :part="matching">
          {if matching_count != nil,
            do: msg(:all_matching_count, count: matching_count),
            else: msg(:all_matching)}
        </span>
        <Pyro.Components.Button
          :else
          :part="select_matching"
          label={if matching_count != nil,
            do: msg(:select_matching_count, count: matching_count),
            else: msg(:select_matching)}
          variant={:ghost}
          size={:sm}
          :on-click={emit(:select_all_matching)}
        />
      </div>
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
      <span :if={handled?(:move)} :part="help" id={id_of(:help)}>{msg(:reorder_help)}</span>
      <span :if={handled?(:column_move)} :part="column_help" id={id_of(:column_help)}>
        {msg(:reorder_help)}
      </span>
      <span
        :if={handled?(:move) or handled?(:column_move)}
        :part="status"
        data-picked={msg(:reorder_picked, name: "{name}", position: "{position}", count: "{count}")}
        data-moved={msg(:reorder_moved, name: "{name}", position: "{position}", count: "{count}")}
        data-dropped={msg(:reorder_dropped, name: "{name}")}
        data-cancelled={msg(:reorder_cancelled, name: "{name}")}
      ></span>
      <div :part="frame">
        <div :part="scroll">
          <table
            :part="table"
            role={if grid, do: "grid", else: nil}
            data-activatable={handled?(:activate) and ""}
            data-lead={if(handled?(:move), do: 1, else: 0) +
              if handled?(:selection_toggle), do: 1, else: 0}
            aria-busy={busy}
            :on-click={controller(:clicked)}
            :on-dblclick={controller(:double_clicked)}
          >
            <caption :part="caption">{label}</caption>
            <thead>
              <tr :part="head_row">
                <th :if={handled?(:move)} :part="handle_head" scope="col">
                  <span :sr-only>{msg(:reorder)}</span>
                </th>
                <th :if={handled?(:selection_toggle)} :part="select_head" scope="col">
                  <input
                    :if={handled?(:selection_toggle_all)}
                    :part="select_all"
                    type="checkbox"
                    aria-label={msg(:select_all)}
                    checked={if all_selected != nil,
                      do: all_selected == true,
                      else: not Enum.empty?(rows) and Enum.all?(rows, &(&1.selected == true))}
                    indeterminate={if some_selected != nil,
                      do: some_selected == true,
                      else:
                        Enum.any?(rows, &(&1.selected == true)) and
                          not Enum.all?(rows, &(&1.selected == true))}
                    :on-click={emit(:selection_toggle_all)}
                  />
                  <span :else :sr-only>{msg(:select_head)}</span>
                </th>
                <th
                  :for={{c, ci} <-
                    Enum.with_index(
                      Enum.filter(list_order(col, column_order), fn c ->
                        not column_hidden(c.id, c.show, c.hidden, hidden_columns)
                      end)
                    )}
                  :key={c.id}
                  :part="th"
                  scope="col"
                  data-id={c.id}
                  data-label={c.label}
                  data-column={c.id}
                  data-align={c.align}
                  data-size={c.size}
                  data-first={ci == 0 and ""}
                  data-sorted={c.sort != nil and ""}
                  aria-sort={if c.sort != nil and (c.sort_position || 1) == 1,
                    do: if(c.sort == :asc, do: "ascending", else: "descending"),
                    else: nil}
                >
                  <button
                    :if={handled?(:column_move)}
                    :part="column_handle"
                    type="button"
                    aria-label={msg(:move_column, label: c.label)}
                    aria-describedby={id_of(:column_help)}
                    title={msg(:drag_column)}
                  >
                    <Pyro.Components.Icon name="grip" size={:sm} />
                  </button>

                  <button
                    :if={c.sortable == true and handled?(:sort)}
                    :part="sort"
                    type="button"
                    title={msg(:sort_help)}
                    data-column={c.id}
                  >
                    <span :part="header"><:slot name="header" arg={c.id}>{c.label}</:slot></span>
                    <.sort_state c={c} sorted={Enum.count(Enum.filter(col, &(&1.sort != nil)))} />
                    <span :part="sort_icon" aria-hidden="true">
                      <Pyro.Components.Icon :if={c.sort == nil} name="sort" size={:sm} />
                      <Pyro.Components.Icon :if={c.sort == :asc} name="sort-asc" size={:sm} />
                      <Pyro.Components.Icon :if={c.sort == :desc} name="sort-desc" size={:sm} />
                      <span
                        :if={c.sort != nil and Enum.count(Enum.filter(col, &(&1.sort != nil))) > 1}
                        :part="sort_position"
                      >
                        {Integer.to_string(c.sort_position || 1)}
                      </span>
                    </span>
                  </button>
                  <span :else :part="header"><:slot name="header" arg={c.id}>{c.label}</:slot></span>
                </th>
                <th
                  :if={slotted?(:row_actions) or handled?(:columns_change)}
                  :part="actions_head"
                  scope="col"
                >
                  <span :if={not handled?(:columns_change)} :sr-only>{msg(:actions_head)}</span>
                  <span :else :part="columns_box">
                    <button
                      :part="columns_button"
                      :concept={control(:ghost, nil, :sm)}
                      type="button"
                      aria-label={msg(:columns)}
                      title={msg(:columns)}
                      popovertarget={id_of(:columns_panel)}
                      aria-haspopup="dialog"
                    >
                      <Pyro.Components.Icon name="columns" size={:sm} />
                    </button>
                    <div
                      :part="columns_panel"
                      id={id_of(:columns_panel)}
                      popover="auto"
                      role="dialog"
                      aria-label={msg(:columns)}
                      :on-click={controller(:columns_clicked)}
                    >
                      <p :part="columns_title">{msg(:columns)}</p>
                      <ul :part="columns_list">
                        <li
                          :for={c <- list_order(col, column_order)}
                          :key={c.id}
                          :part="column_item"
                          data-id={c.id}
                          data-label={c.label}
                          data-column={c.id}
                          data-hidden={column_hidden(c.id, c.show, c.hidden, hidden_columns) and ""}
                        >
                          <button
                            :if={handled?(:column_move)}
                            :part="column_grip"
                            type="button"
                            aria-label={msg(:move_column, label: c.label)}
                            aria-describedby={id_of(:column_help)}
                            title={msg(:drag_column)}
                          >
                            <Pyro.Components.Icon name="grip" size={:sm} />
                          </button>
                          <label :part="column_label">
                            <input
                              :part="column_check"
                              type="checkbox"
                              checked={not column_hidden(c.id, c.show, c.hidden, hidden_columns)}
                              disabled={c.show == :always}
                              data-column={c.id}
                            />
                            <span :part="column_name">{c.label}</span>
                          </label>
                        </li>
                      </ul>
                    </div>
                  </span>
                </th>
              </tr>
            </thead>
            <tbody :part="body">
              <tr :if={slotted?(:new_row)} :part="new_row">
                <td
                  :part="new_row_cell"
                  colspan={Enum.count(
                    Enum.filter(list_order(col, column_order), fn c ->
                      not column_hidden(c.id, c.show, c.hidden, hidden_columns)
                    end)
                  ) +
                    if(handled?(:move), do: 1, else: 0) +
                    if(handled?(:selection_toggle), do: 1, else: 0) +
                    if(slotted?(:row_actions) or handled?(:columns_change), do: 1, else: 0)}
                >
                  <:slot name="new_row" />
                </td>
              </tr>
              <.group_rows
                :for={g <-
                  [%{id: "", label: "", count: nil, summaries: nil}] ++
                    Enum.filter(groups, fn g ->
                      Enum.any?(rows, fn r -> (r.group || "") == g.id end)
                    end)}
                :key={g.id}
                g={g}
              />
            </tbody>
            <tfoot :if={Enum.any?(
              Enum.filter(list_order(col, column_order), fn c ->
                not column_hidden(c.id, c.show, c.hidden, hidden_columns)
              end),
              fn c -> c.summary != nil end
            )}>
              <tr :part="foot_row">
                <td :if={handled?(:move)} :part="foot_handle_cell"></td>
                <td :if={handled?(:selection_toggle)} :part="foot_select_cell"></td>
                <td
                  :for={{c, ci} <-
                    Enum.with_index(
                      Enum.filter(list_order(col, column_order), fn c ->
                        not column_hidden(c.id, c.show, c.hidden, hidden_columns)
                      end)
                    )}
                  :key={c.id}
                  :part="foot_cell"
                  data-column={c.id}
                  data-align={c.align}
                  data-first={ci == 0 and ""}
                >
                  <span :if={c.summary != nil} :part="summary">{c.summary}</span>
                  <span :if={c.summary == nil and ci == 0} :part="foot_label">{msg(:total)}</span>
                </td>
                <td :if={slotted?(:row_actions) or handled?(:columns_change)} :part="foot_trail"></td>
              </tr>
            </tfoot>
          </table>
        </div>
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
      min-inline-size: 0;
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

    [part~="help"], [part~="column-help"], [part~="status"], [part~="caption"] {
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
      min-inline-size: 0;
      overflow: hidden;
      border-radius: --radius(control);
    }

    /* After the scroll, so the bar paints over the table. */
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
      animation: data-table-busy calc(--duration(slow) * 4) --easing(standard) infinite;
    }

    @keyframes data-table-busy {
      from {
        inset-inline-start: -30%;
      }

      to {
        inset-inline-start: 100%;
      }
    }

    /* Isolated, so the sticky cells stack inside it. */
    [part~="scroll"] {
      position: relative;
      isolation: isolate;
      max-block-size: calc(100dvh - 8rem);
      overflow: auto;
      overscroll-behavior: contain auto;
      border: solid --border-width(control) --color(neutral, muted);
      border-radius: --radius(control);
      background-color: --color(neutral, surface);
    }

    [part~="table"] {
      inline-size: 100%;
      border-collapse: separate;
      border-spacing: 0;
      font-size: --font-size(control);
      font-variant-numeric: tabular-nums;
    }

    :host([data-busy]) [part~="body"] {
      opacity: 0.8;
      transition: opacity --duration(base) --easing(standard);
    }

    /* The header stays over the sticky cells of the body, which come later. */
    [part~="handle-head"], [part~="select-head"], [part~="th"], [part~="actions-head"] {
      position: sticky;
      inset-block-start: 0;
      z-index: --z(sticky);
      vertical-align: middle;
      block-size: --size(control);
      padding: 0 --space(3);
      border-block-end: solid --border-width(control) --color(neutral, accent);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.04em;
      text-align: start;
      text-transform: uppercase;
      white-space: nowrap;
    }

    [part~="th"]:is([data-sorted]) {
      color: --color(neutral, contrast);
    }

    [part~="th"]:is([data-align="end"]), [part~="cell"]:is([data-align="end"]) {
      text-align: end;
    }

    [part~="th"]:is([data-align="center"]), [part~="cell"]:is([data-align="center"]) {
      text-align: center;
    }

    /* The columns take the form tracks of the design, as form items do. */
    [part~="th"]:is([data-size="code"]) {
      min-inline-size: --size(track_code);
    }

    [part~="th"]:is([data-size="term"]) {
      min-inline-size: --size(track_term);
    }

    [part~="th"]:is([data-size="name"]) {
      min-inline-size: --size(track_name);
    }

    [part~="th"]:is([data-size="phrase"]) {
      min-inline-size: --size(track_phrase);
    }

    [part~="th"]:is([data-size="prose"]) {
      min-inline-size: --width(prose);
    }

    [part~="sort"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      margin-inline: calc(-1 * --space(2));
      padding: --space(1) --space(2);
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      letter-spacing: inherit;
      text-transform: inherit;
      cursor: pointer;
      transition: background-color --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="sort-icon"] {
      display: inline-flex;
      gap: 1px;
      align-items: center;
      color: --color(primary, accent);
    }

    [part~="sort-position"] {
      font-size: --font-size(caption);
      font-weight: --font-weight(heading);
      letter-spacing: 0;
    }

    [part~="row"] {
      outline: none;
      background-color: --color(neutral, surface);
      transition: background-color --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="table"]:is([data-activatable]) [part~="row"] {
      cursor: pointer;
    }

    [part~="row"]:is([data-selected]) {
      background-color: --color(primary, subtle);
    }

    [part~="row"]:is([data-picked]) {
      background-color: --color(primary, selected);
    }

    [part~="row"]:is([data-dragging], [data-pending]) {
      opacity: 0.45;
    }

    [part~="row"]:is([data-drop="before"]) {
      box-shadow: inset 0 --border-width(strong) 0 --color(primary, accent);
    }

    [part~="row"]:is([data-drop="after"]) {
      box-shadow: inset 0 calc(-1 * --border-width(strong)) 0 --color(primary, accent);
    }

    [part~="handle-cell"], [part~="select-cell"], [part~="cell"], [part~="actions-cell"] {
      vertical-align: middle;
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      background-color: inherit;
    }

    [part~="value"] {
      display: inline-block;
      vertical-align: middle;
      min-inline-size: 0;
      max-inline-size: 100%;
    }

    [part~="cell"]:is([data-clip]) [part~="value"] {
      display: block;
      max-inline-size: --size(track_phrase);
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    [part~="cell"]:is([data-clip]):focus-within [part~="value"], [part~="cell"]:is([data-clip]):focus [part~="value"] {
      white-space: normal;
    }

    [part~="meta"] {
      display: inline-flex;
      vertical-align: middle;
      margin-inline-start: --space(1);
    }

    /* A masked cell: dots, and Show beside them. */
    [part~="mask"] {
      display: inline-flex;
      gap: --space(2);
      align-items: center;
      color: --color(neutral, contrast_muted);
    }

    [part~="dots"] {
      letter-spacing: 0.1em;
    }

    [part~="cell"] {
      outline: none;
    }

    :host([data-grid]) [part~="cell"]:focus-visible {
      border-radius: 2px;
      outline: solid --border-width(strong) --color(primary, accent);
      outline-offset: calc(-1 * --border-width(strong));
    }

    [part~="cell"]:is([data-editable]) {
      cursor: text;

      &:hover {
        box-shadow: inset 0 0 0 --border-width(control) --color(neutral, accent);
      }
    }

    [part~="cell"]:is([data-editing]) {
      padding-block: --space(1);
      background-color: --color(neutral, surface);
      box-shadow: inset 0 0 0 --border-width(strong) --color(primary, accent);
    }

    /* The toggle of a row's details, before its first value (and the
       space after it in the template). */
    [part~="expand"] {
      display: inline-grid;
      place-items: center;
      vertical-align: middle;
      inline-size: --size(control_sm);
      block-size: --size(control_sm);
      margin-inline: calc(-1 * --space(1)) 0;
      padding: 0;
      border: 0;
      border-radius: --radius(control);
      outline: none;
      background-color: transparent;
      color: --color(neutral, contrast_muted);
      cursor: pointer;
      transition: transform --duration(fast) --easing(standard);

      &:hover {
        background-color: --color(neutral, hover);
        color: --color(neutral, contrast);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
        outline-offset: calc(-1 * --border-width(strong));
      }
    }

    [part~="expand"]:is([aria-expanded="true"]) {
      transform: rotate(90deg);
    }

    [part~="expansion-cell"] {
      padding: --space(3) --space(4);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
    }

    /* A group's head: its toggle and label, and the summaries of its columns. */
    [part~="group-handle-cell"], [part~="group-select-cell"], [part~="group-cell"], [part~="group-trail"] {
      vertical-align: middle;
      padding: --space(1) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast);
      font-weight: --font-weight(strong);
      white-space: nowrap;
    }

    [part~="group-cell"]:is([data-align="end"]), [part~="foot-cell"]:is([data-align="end"]) {
      text-align: end;
    }

    [part~="group-cell"]:is([data-align="center"]), [part~="foot-cell"]:is([data-align="center"]) {
      text-align: center;
    }

    [part~="group-toggle"] {
      display: inline-flex;
      gap: --space(1);
      align-items: center;
      margin-inline: calc(-1 * --space(2));
      padding: --space(1) --space(2);
      border: 0;
      border-radius: --radius(small);
      outline: none;
      background-color: transparent;
      color: inherit;
      font: inherit;
      cursor: pointer;

      &:hover {
        background-color: --color(neutral, hover);
      }

      &:focus-visible {
        outline: solid --border-width(strong) --color(primary, accent);
      }
    }

    [part~="group-chevron"] {
      color: --color(neutral, contrast_muted);
      transition: transform --duration(fast) --easing(standard);
    }

    [part~="group-toggle"]:is([aria-expanded="false"]) [part~="group-chevron"] {
      transform: rotate(-90deg);
    }

    [part~="group-summary"] {
      color: --color(neutral, contrast_muted);
      font-weight: --font-weight(medium);
    }

    /* The column summaries, under the rows. */
    [part~="foot-handle-cell"], [part~="foot-select-cell"], [part~="foot-cell"], [part~="foot-trail"] {
      position: sticky;
      inset-block-end: 0;
      z-index: --z(sticky);
      vertical-align: middle;
      padding: --space(2) --space(3);
      border-block-start: solid --border-width(control) --color(neutral, accent);
      background-color: --color(neutral, subtle);
      color: --color(neutral, contrast);
      font-weight: --font-weight(strong);
      white-space: nowrap;
    }

    [part~="foot-label"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      letter-spacing: 0.04em;
      text-transform: uppercase;
    }

    [part~="selection"] {
      display: flex;
      flex-wrap: wrap;
      gap: --space(2);
      align-items: center;
    }

    [part~="matching"] {
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    [part~="new-row-cell"] {
      padding: --space(2) --space(3);
      border-block-end: solid --border-width(control) --color(neutral, muted);
      background-color: --color(neutral, subtle);
    }

    [part~="editor"] {
      min-inline-size: --size(track_term);
    }

    /*
     * The leading columns (the handle, the checkbox), the first and the
     * trailing column are sticky; the table's `data-lead` counts the leading
     * columns before the first.
     */
    [part~="handle-head"], [part~="select-head"], [part~="handle-cell"], [part~="select-cell"] {
      position: sticky;
      inset-inline-start: 0;
      inline-size: --size(control);
      min-inline-size: --size(control);
      max-inline-size: --size(control);
      padding-inline: 0;
      text-align: center;
    }

    [part~="table"]:is([data-lead="2"]) [part~="select-head"], [part~="table"]:is([data-lead="2"]) [part~="select-cell"] {
      inset-inline-start: --size(control);
    }

    [part~="handle-head"], [part~="select-head"] {
      z-index: --z(sticky_top);
    }

    [part~="th"]:is([data-first]), [part~="cell"]:is([data-first]) {
      position: sticky;
      inset-inline-start: 0;
      box-shadow: inset calc(-1 * --border-width(control)) 0 0 --color(neutral, muted);
    }

    [part~="table"]:is([data-lead="1"]) [part~="th"]:is([data-first]), [part~="table"]:is([data-lead="1"]) [part~="cell"]:is([data-first]) {
      inset-inline-start: --size(control);
    }

    [part~="table"]:is([data-lead="2"]) [part~="th"]:is([data-first]), [part~="table"]:is([data-lead="2"]) [part~="cell"]:is([data-first]) {
      inset-inline-start: calc(2 * --size(control));
    }

    [part~="th"]:is([data-first]) {
      z-index: --z(sticky_top);
    }

    [part~="actions-head"], [part~="actions-cell"] {
      position: sticky;
      inset-inline-end: 0;
      inline-size: 1%;
      padding-block: 0;
      padding-inline: --space(1);
      text-align: end;
      white-space: nowrap;
    }

    [part~="actions-head"] {
      z-index: --z(sticky_top);
    }

    @media (min-width: 64rem) {
      [part~="th"]:is([data-first]), [part~="cell"]:is([data-first]) {
        position: static;
        box-shadow: none;
      }
    }

    [part~="select-all"], [part~="select"], [part~="column-check"] {
      vertical-align: middle;
      inline-size: --size(icon);
      block-size: --size(icon);
      margin: 0;
      accent-color: --color(primary, accent);
      cursor: pointer;
    }

    /* A ghost icon button that grabs (no control concept: it owns the cursor). */
    [part~="handle"] {
      display: inline-grid;
      place-items: center;
      vertical-align: middle;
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

    /* The grips of the columns: in a header before its label (and the
       space after it in the template), in the panel before the checkbox. */
    [part~="column-handle"], [part~="column-grip"] {
      display: inline-grid;
      flex: none;
      place-items: center;
      vertical-align: middle;
      inline-size: --size(icon_lg);
      block-size: --size(icon_lg);
      margin-inline: calc(-1 * --space(1)) 0;
      padding: 0;
      border: 0;
      border-radius: --radius(small);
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

    [part~="column-grip"] {
      margin-inline: --space(1) 0;
    }

    [part~="column-handle"]:is([aria-pressed="true"]), [part~="column-grip"]:is([aria-pressed="true"]) {
      cursor: grabbing;
    }

    /* With a mouse, a header's grip shows on hover; the keyboard and touch
       always reach it. */
    @media (hover: hover) {
      [part~="th"]:not(:hover, :focus-within, [data-picked]) [part~="column-handle"] {
        opacity: 0;
      }
    }

    [part~="th"]:is([data-picked]) {
      background-color: --color(primary, selected);
      color: --color(neutral, contrast);
    }

    [part~="th"]:is([data-dragging]):not([data-column-dragging]), [part~="column-item"]:is([data-dragging]) {
      opacity: 0.45;
    }

    /* A header dragged by the pointer: its whole column (the header, the
       cells, the group rows' and the footer's) follows the pointer, lifted
       over the others, and the columns that it passes slide aside to open
       its new place. The controller sets the attributes and the moves.
       The header and the footer stay sticky, over the other sticky cells,
       with their own fill. */
    [part~="th"], [part~="foot-cell"] {
      &:is([data-column-dragging]) {
        z-index: --z(sticky_top);
      }
    }

    [part~="cell"], [part~="group-cell"] {
      &:is([data-column-dragging]) {
        position: relative;
        z-index: --z(raised);
        background-color: --color(neutral, surface);
      }
    }

    [part~="th"], [part~="cell"], [part~="group-cell"], [part~="foot-cell"] {
      &:is([data-column-dragging]) {
        box-shadow: --shadow(floating);
        pointer-events: none;
      }

      &:is([data-column-shifted]) {
        transition: translate --duration(fast) --easing(standard);
      }
    }

    @media (prefers-reduced-motion: reduce) {
      [part~="th"], [part~="cell"], [part~="group-cell"], [part~="foot-cell"] {
        &:is([data-column-shifted]) {
          transition: none;
        }
      }
    }

    [part~="th"]:is([data-drop="before"]) {
      box-shadow: inset --border-width(strong) 0 0 --color(primary, accent);
    }

    [part~="th"]:is([data-drop="after"]) {
      box-shadow: inset calc(-1 * --border-width(strong)) 0 0 --color(primary, accent);
    }

    [part~="column-item"]:is([data-picked]) {
      background-color: --color(primary, selected);
    }

    [part~="column-item"]:is([data-drop="before"]) {
      box-shadow: inset 0 --border-width(strong) 0 --color(primary, accent);
    }

    [part~="column-item"]:is([data-drop="after"]) {
      box-shadow: inset 0 calc(-1 * --border-width(strong)) 0 --color(primary, accent);
    }

    /* A popover in the top layer, so it needs no z-index. It sits under the
       Columns button, its implicit anchor, lined up with its end. */
    [part~="columns-panel"] {
      inset: auto;
      position-area: block-end span-inline-start;
      position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline;
      inline-size: --size(menu);
      max-block-size: min(--size(popover), 70vh);
      margin: --space(1) 0;
      padding: --space(2);
      overflow: auto;
      border: solid --border-width(control) --color(neutral, accent);
      border-radius: --radius(container);
      background-color: --color(neutral, surface);
      color: --color(neutral, contrast);
      box-shadow: --shadow(floating);
      font-size: --font-size(control);
      font-weight: --font-weight(regular);
      letter-spacing: normal;
      text-align: start;
      text-transform: none;
      white-space: normal;
    }

    [part~="columns-title"] {
      margin: 0;
      padding: --space(1) --space(2);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
      letter-spacing: 0.04em;
      text-transform: uppercase;
    }

    [part~="columns-list"] {
      margin: 0;
      padding: 0;
    }

    [part~="column-item"] {
      display: flex;
      gap: --space(1);
      align-items: center;
      border-radius: --radius(small);

      &:hover {
        background-color: --color(neutral, hover);
      }
    }

    [part~="column-item"]:is([data-hidden]) {
      color: --color(neutral, contrast_muted);
    }

    [part~="column-label"] {
      display: flex;
      flex: 1 1 auto;
      gap: --space(2);
      align-items: center;
      min-inline-size: 0;
      padding: --space(1) --space(2);
      cursor: pointer;
    }

    [part~="column-name"] {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    """

    messages do
      message :reorder_picked,
              "{$name}, position {$position} of {$count}. Picked up. Use the arrow keys to move, Space or Enter to drop, Escape to cancel.",
              doc: "The status after a row is picked up."

      message :reorder_moved, "{$name}, position {$position} of {$count}. Moved.",
        doc: "The status after a move."

      message :reorder_dropped, "{$name}. Dropped, not moved.",
        doc: "The status after a drop at the same place."

      message :reorder_cancelled, "{$name}. Move cancelled.",
        doc: "The status after a move is cancelled."

      message :reorder_off, "Reordering is off.",
        doc: "Why the order cannot change, when the app gives no reason."

      message :reorder_on, "Turn on reorder", doc: "The button that turns on the reorder."

      message :reorder_help,
              "Drag, or press Space or Enter to pick up, the arrow keys to move, Space or Enter to drop, Escape to cancel.",
              doc: "How to move a row or a column, for assistive technology."

      message :reorder, "Reorder", doc: "The hidden header of the column of handles."
      message :select_all, "Select all rows", doc: "The checkbox that selects every row."
      message :select_head, "Select", doc: "The hidden header of the column of checkboxes."
      message :actions_head, "Actions", doc: "The hidden header of the column of row actions."

      message :sort_help, "Shift+click to add to the sort, Ctrl+click for the empty values",
        doc: "The tooltip of a sort button."

      message :ascending, "sorted ascending", doc: "The hidden state of a column sorted up."
      message :descending, "sorted descending", doc: "The hidden state of a column sorted down."

      message :sort_position, "sort {$position :integer}",
        doc: "The hidden place of a column in a sort by several columns."

      message :nils_first, "empty values first",
        doc: "The hidden state of a column that sorts the empty values first."

      message :nils_last, "empty values last",
        doc: "The hidden state of a column that sorts the empty values last."

      message :move, "Move {$label}", doc: "The accessible name of the handle of a row."
      message :drag, "Drag to move", doc: "The tooltip of the handle of a row."
      message :select, "Select {$label}", doc: "The accessible name of the checkbox of a row."
      message :columns, "Columns", doc: "The button and the panel of the shown columns."

      message :move_column, "Move the column {$label}",
        doc: "The accessible name of the grip of a column."

      message :drag_column, "Drag to move the column", doc: "The tooltip of the grip of a column."

      message :hidden, "Hidden value",
        doc: "The text that assistive technology reads for a masked cell."

      message :show, "Show", doc: "The text of the button that reveals a masked cell."

      message :group_count, "{$label} ({$count :integer})",
        doc: "The head of a group of rows: its label and the number of its rows."

      message :total, "Total",
        doc: "The label of the row of the column summaries, when the first column has none."

      message :details, "Details of {$label}",
        doc: "The accessible name of the toggle that opens or closes the details of a row."

      message :select_matching, "Select all matching",
        doc: "The button that selects every matching record, when their number is unknown."

      message :select_matching_count, "Select all {$count :integer} matching",
        doc: "The button that selects every matching record, with their number."

      message :all_matching, "All matching selected",
        doc: "The bar, when every matching record is selected and their number is unknown."

      message :all_matching_count, "All {$count :integer} matching selected",
        doc: "The bar, when every matching record is selected, with their number."
    end

    stories do
      story :default do
        props label: "Batches",
              rows: [
                %{id: "b1", label: "B-041", style: "IPA", volume: "1200"},
                %{id: "b2", label: "B-042", style: "Stout", volume: "800"},
                %{id: "b3", label: "B-043", style: "Helles", volume: "1600"}
              ]

        slots col: [
                {[id: "label", label: "Batch", sortable: true, sort: :asc], [{:arg, :label}]},
                {[id: "style", label: "Style", sortable: true], [{:arg, :style}]},
                {[id: "volume", label: "Volume (L)", align: :end], [{:arg, :volume}]}
              ]

        handles [:sort, :activate]
        part :sort
        part :caption
        text :caption, "Batches"
        text :value, "B-041"
      end

      story :selection_and_reorder do
        props label: "Batches",
              rows: [
                %{id: "b1", label: "B-041", selected: true},
                %{id: "b2", label: "B-042"},
                %{id: "b3", label: "B-043"}
              ]

        slots col: [{[id: "label", label: "Batch"], [{:arg, :label}]}]
        handles [:selection_toggle, :selection_toggle_all, :move]
        part :handle
        part :select
        part :select_all
        part :status
      end

      story :grid do
        props label: "Recipe",
              grid: true,
              rows: [
                %{id: "malt", label: "Pale malt", amount: "4.5", editing: ["amount"]},
                %{id: "hops", label: "Citra", amount: "0.1"}
              ]

        slots col: [
                {[id: "label", label: "Ingredient"], [{:arg, :label}]},
                {[id: "amount", label: "Amount (kg)", align: :end, editable: true],
                 [{:arg, :amount}]}
              ],
              editor: [
                {Pyro.Components.TextInput,
                 label: {:arg, [:row, :label]}, hide_label: true, value: {:arg, [:row, :amount]}}
              ]

        handles [:edit_cell, :commit_cell, :cancel_cell]
        root attrs: [data_grid: true]
        part :editor
      end

      # A masked column: each cell shows dots and Show until the row
      # reveals the column.
      story :masked do
        props label: "Suppliers",
              rows: [
                %{id: "s1", label: "Hop Farm", iban: "DE89 3704 0044"},
                %{id: "s2", label: "Malt House", iban: "DE12 5001 0517", revealed: ["iban"]}
              ]

        slots col: [
                {[id: "label", label: "Supplier"], [{:arg, :label}]},
                {[id: "iban", label: "IBAN", masked: true], [{:arg, :iban}]}
              ]

        handles [:reveal]
        part :mask
        part :reveal
        text :dots, "••••••••"
      end

      story :header_and_new_row do
        props label: "Batches", rows: [%{id: "b1", label: "B-041"}]

        slots col: [{[id: "label", label: "Batch"], [{:arg, :label}]}],
              header: ["#", {:arg, []}],
              new_row: "New batch"

        text :header, "#label"
        text :new_row_cell, "New batch"
      end

      story :columns do
        props label: "Batches",
              rows: [%{id: "b1", label: "B-041", style: "IPA", volume: "1200"}]

        slots col: [
                {[id: "label", label: "Batch"], [{:arg, :label}]},
                {[id: "style", label: "Style", hidden: true], [{:arg, :style}]},
                {[id: "volume", label: "Volume (L)"], [{:arg, :volume}]}
              ]

        handles [:columns_change, :column_move]
        part :columns_button
        part :columns_panel
        part :column_handle
        part :column_grip
      end

      # Batch always shows; ABV is optional: hidden until the user shows it.
      story :optional_columns do
        props label: "Batches", rows: [%{id: "b1", label: "B-041", abv: "6.5"}]

        slots col: [
                {[id: "label", label: "Batch", show: :always], [{:arg, :label}]},
                {[id: "abv", label: "ABV", show: :optional], [{:arg, :abv}]}
              ]

        text :head_row, "Batch"
        no_part :columns_button
      end

      # The caller owns the hidden columns; the panel toggles them.
      story :hidden_columns do
        props label: "Batches",
              hidden_columns: ["abv"],
              rows: [%{id: "b1", label: "B-041", style: "IPA", abv: "6.5"}]

        slots col: [
                {[id: "label", label: "Batch", show: :always], [{:arg, :label}]},
                {[id: "style", label: "Style"], [{:arg, :style}]},
                {[id: "abv", label: "ABV", show: :optional], [{:arg, :abv}]}
              ]

        handles columns_change: {:hidden_columns, :hidden}
        part :columns_button
        part :columns_panel
      end

      # The caller keeps the user's order: Volume first, then Batch. Style,
      # which the order does not list, keeps its place.
      story :column_order do
        props label: "Batches",
              column_order: ["volume", "label"],
              rows: [%{id: "b1", label: "B-041", style: "IPA", volume: "1200"}]

        slots col: [
                {[id: "label", label: "Batch"], [{:arg, :label}]},
                {[id: "style", label: "Style"], [{:arg, :style}]},
                {[id: "volume", label: "Volume (L)", summary: "1,200"], [{:arg, :volume}]}
              ]

        handles [:columns_change, :column_move]
        text :header, "Volume (L)"
        text :cell, "1200"
        text :foot_cell, "1,200"
        text :column_name, "Volume (L)"
      end

      story :german do
        locale "de"

        props label: "Sude",
              reorder_enabled: false,
              rows: [%{id: "b1", label: "B-041", selected: true}, %{id: "b2", label: "B-042"}]

        slots col: [{[id: "label", label: "Sud", sortable: true, sort: :desc], [{:arg, :label}]}]
        handles [:sort, :selection_toggle, :selection_toggle_all, :move]
        text :reason, "Das Umsortieren ist aus."
      end

      # Rows with details: the toggle before the first value opens a row of
      # its own below the row, which the `expansion` slot fills.
      story :expansion do
        props label: "Batches",
              rows: [
                %{id: "b1", label: "B-041", style: "IPA", expanded: true},
                %{id: "b2", label: "B-042", style: "Stout"}
              ]

        slots col: [{[id: "label", label: "Batch"], [{:arg, :label}]}],
              expansion: ["Style: ", {:arg, :style}]

        handles [:expand]
        part :expand
        part :expansion
        text :expansion_cell, "Style: IPA"
      end

      # Every row of the page is selected, and more records match: the bar
      # above the table offers them all. The caller owns the selection.
      story :select_all_matching do
        props label: "Batches",
              more_matching: true,
              matching_count: 120,
              rows: [
                %{id: "b1", label: "B-041", selected: true},
                %{id: "b2", label: "B-042", selected: true}
              ]

        slots col: [{[id: "label", label: "Batch"], [{:arg, :label}]}]
        handles [:selection_toggle, :selection_toggle_all, :select_all_matching]
        text :select_matching, "Select all 120 matching"
        no_part :matching
      end

      # The rows in groups by stage, each with its count and the sum of its
      # volume; the column summaries in the footer.
      story :grouped do
        props label: "Batches",
              groups: [
                %{
                  id: "brewing",
                  label: "Brewing",
                  count: 2,
                  summaries: [%{column: "volume", value: "2,000"}]
                },
                %{id: "packaging", label: "Packaging", count: 1, summaries: []}
              ],
              collapsed: ["packaging"],
              rows: [
                %{id: "b1", label: "B-041", volume: "1200", group: "brewing"},
                %{id: "b2", label: "B-042", volume: "800", group: "brewing"},
                %{id: "b3", label: "B-043", volume: "1600", group: "packaging"}
              ]

        slots col: [
                {[id: "label", label: "Batch"], [{:arg, :label}]},
                {[id: "volume", label: "Volume (L)", align: :end, summary: "3,600"],
                 [{:arg, :volume}]}
              ]

        handles [:group_toggle]
        part :group_row
        part :group_toggle
        part :foot_row
        text :group_label, "Brewing (2)"
        text :group_summary, "2,000"
        text :summary, "3,600"
        text :foot_label, "Total"
      end

      # Column summaries without groups: the first column has none, so its
      # footer cell says "Total".
      story :summaries do
        props label: "Batches",
              rows: [
                %{id: "b1", label: "B-041", volume: "1200"},
                %{id: "b2", label: "B-042", volume: "800"}
              ]

        slots col: [
                {[id: "label", label: "Batch"], [{:arg, :label}]},
                {[id: "volume", label: "Volume (L)", align: :end, summary: "2,000"],
                 [{:arg, :volume}]}
              ]

        part :foot_row
        no_part :group_row
        text :summary, "2,000"
        text :foot_label, "Total"
      end

      story :german_groups do
        locale "de"

        props label: "Sude",
              groups: [%{id: "brewing", label: "Brauen", count: 1}],
              rows: [%{id: "b1", label: "B-041", volume: "1200", group: "brewing"}]

        slots col: [
                {[id: "label", label: "Sud"], [{:arg, :label}]},
                {[id: "volume", label: "Volumen (L)", summary: "1.200"], [{:arg, :volume}]}
              ]

        text :group_title, "Brauen (1)"
        text :foot_label, "Gesamt"
      end

      story :german_details do
        locale "de"

        props label: "Sude",
              all_matching: true,
              rows: [%{id: "b1", label: "B-041", selected: true, expanded: true}]

        slots col: [{[id: "label", label: "Sud"], [{:arg, :label}]}],
              expansion: ["Details"]

        handles [:selection_toggle, :selection_toggle_all, :select_all_matching, :expand]
        text :matching, "Alle passenden ausgewählt"
      end
    end

    conformance do
      behavior "Show on a masked cell sends reveal; a revealed cell shows its value" do
        story :masked
        visible text: "DE12 5001 0517"
        click part: :reveal
        emitted :reveal, id: "s1", column: "iban"
      end

      behavior "a sort button sends sort; Shift adds the column" do
        story :default
        click text: "Style"
        emitted :sort, column: "style", multiple: false, toggle_nil: false
      end

      behavior "Up, Down, Home and End move between the rows; Enter opens" do
        story :default
        focus part: :row
        press "ArrowDown"
        press "End"
        press "Home"
        press "Enter"
        emitted :activate, id: "b1"
      end

      behavior "a grid moves between the cells; Enter on an editable cell edits" do
        story :grid
        focus part: :cell
        press "ArrowRight"
        press "ArrowDown"
        press "Enter"
        emitted :edit_cell, id: "hops", column: "amount"
      end

      behavior "Enter in a cell's editor keeps the edit" do
        story :grid
        click part: :editor
        press "Enter"
        emitted :commit_cell, id: "malt", column: "amount"
      end

      behavior "Escape in a cell's editor drops the edit" do
        story :grid
        click part: :editor
        press "Escape"
        emitted :cancel_cell, id: "malt", column: "amount"
      end

      behavior "the column panel shows and hides the columns" do
        story :columns
        click part: :columns_button
        # The first checkbox, Batch's: it hides that column.
        click part: :column_check
        emitted :columns_change, ids: ["volume"]
      end

      behavior "the column panel shows a hidden column, with the hidden ones" do
        story :hidden_columns
        click part: :columns_button
        click text: "ABV"
        emitted :columns_change, ids: ["label", "style", "abv"], hidden: []
      end

      behavior "a header's grip moves a column with the keyboard" do
        story :columns
        focus part: :column_handle
        press " "
        press "ArrowRight"
        press " "
        emitted :column_move, id: "label", target: "volume", position: "after"
      end

      behavior "a grip in the column panel moves a column with the keyboard" do
        story :columns
        click part: :columns_button
        focus part: :column_grip
        press " "
        press "ArrowDown"
        press " "
        emitted :column_move, id: "label", target: "style", position: "after"
      end

      behavior "a header's grip moves a column along the row of headers, in the caller's order" do
        story :column_order
        focus part: :column_handle
        press " "
        press "ArrowRight"
        press " "
        emitted :column_move, id: "volume", target: "style", position: "after"
      end

      behavior "the toggle of a row opens and closes its details, with the keyboard too" do
        story :expansion
        attrs part: :expand, aria_expanded: "true"
        click part: :expand
        emitted :expand, id: "b1", expanded: false
        press "Tab"
        focused label: "Details of B-042"
        press "Enter"
        emitted :expand, id: "b2", expanded: true
      end

      behavior "a group's toggle sends group_toggle; a closed group hides its rows" do
        story :grouped
        attrs part: :group_toggle, aria_expanded: "true"
        visible text: "B-041"
        click part: :group_toggle
        emitted :group_toggle, id: "brewing"
      end

      behavior "the offer selects every matching record" do
        story :select_all_matching
        click part: :select_matching
        emitted :select_all_matching
      end

      behavior "a handle moves a row with the keyboard" do
        story :selection_and_reorder
        focus part: :handle
        press " "
        press "ArrowDown"
        press " "
        emitted :move, id: "b1", target: "b2", position: "after"
      end
    end
  end
end
