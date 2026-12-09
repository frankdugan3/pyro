defmodule Pyro.Component.Dsl do
  @moduledoc """
  The Spark extension that defines a component. It holds the API of the
  component (props, events, slots, custom properties), its `~PYRO`
  template and fragments, and its `~CSS` style. It also holds its stories,
  its conformance expectations, and its reorders and motions (`reorder` and
  `motion`, which generate `Pyro.Reorder` and `Pyro.Motion` for the
  controller).

  ```elixir
  component :button do
    description "A button that starts an action."

    prop :label, :string, doc: "The text, when the default slot is empty."
    prop :size, {:enum, [:sm, :md]}, default: :md, reflect?: true, doc: "The size."
    slot :inner_block, doc: "The text of the button."
    event :click, native: true, doc: "The user pressed the button."

    template ~PYRO\"\"\"
    <button :concept={control(variant, intent, size)} type="button">
      <span :part="label"><:slot>{label}</:slot></span>
    </button>
    \"\"\"
  end
  ```
  """

  alias Pyro.Component.Dsl, as: D
  alias Spark.Dsl.{Entity, Section}

  @types """
  `:string`, `:boolean`, `:integer`, `:float`, `:icon` (an icon name of the
  design), `:id`
  (an element id), `{:enum, [atom]}`, `{:list, type}` or
  `{:map, [field: type]}`.
  """

  @prop %Entity{
    name: :prop,
    describe: "A public input of the component.",
    examples: [
      ~s(prop :label, :string, doc: "The text."),
      ~s(prop :size, {:enum, [:sm, :md]}, default: :md, reflect?: true, doc: "The size."),
      ~s(prop :label, :string, text?: true, doc: "The label.")
    ],
    target: D.Prop,
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "The prop name, in snake_case."],
      type: [type: :any, required: true, doc: "The type: " <> @types],
      default: [
        type: :any,
        doc: "The default value. A prop with no default and not required is optional."
      ],
      required?: [type: :boolean, default: false, doc: "When true, the caller must set it."],
      reflect?: [
        type: :boolean,
        default: false,
        doc:
          "When true, the root carries the value as a `data-*` attribute, such as `data-size`, which `style` can select."
      ],
      text?: [
        type: :boolean,
        default: false,
        doc:
          "When true, the string is a text of the interface (a label, a title, a confirmation): a literal that a template passes is translated where the template's extension translates texts, such as pyro_maniac's in Solid."
      ],
      live_view: [
        type: {:one_of, [:link, :navigate, :upload]},
        doc:
          "`:link` for the target of a link: LiveView renders the root with `<.link>`, which also takes `navigate` and `patch`. `:navigate` for a page of the app: an `<a>` whose `href` reads the prop is a `<.link navigate>` in LiveView, and a plain link in Solid. `:upload` for a LiveView upload (`@uploads.photos`), a LiveView-only attr: with it, the template's `<input type=\"file\">` is a `<.live_file_input>` and the element with `:on-drop` its `phx-drop-target`; Solid has no such prop."
      ],
      doc: [type: :string, doc: "Documentation for the prop."],
      guide: [type: :string, doc: "Detailed guidance, in Markdown."]
    ]
  }

  @event %Entity{
    name: :event,
    describe: """
    An event of the component. A `native` event is an event of the root
    element: LiveView callers write `phx-click`, Solid callers `onClick`,
    and nothing is generated for it. A named event that is one native event
    on a part is `on: {:click, :close}`.

    The template fires it with `emit`, also from a nested component's event
    (`:on-select={emit(:row_menu, row: r.id, item: detail(:id))}`, where
    `detail(:id)` reads the child's detail). An `if` or a `cond` on the
    child's detail picks the event, and each branch is typed against its
    own event. `Pyro.Template.Types` has the rules ("Events of nested
    components").
    """,
    examples: [
      ~s(event :click, native: true, doc: "The user pressed the button."),
      ~s(event :dismiss, on: {:click, :close}, doc: "The user closed it.")
    ],
    target: D.Event,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The event name, in snake_case."],
      native: [type: :boolean, default: false, doc: "When true, the root's native event."],
      on: [
        type: :any,
        doc: "`{native_event, part}` for a named event that is one native event on a part."
      ],
      detail: [type: :keyword_list, default: [], doc: "The detail keys and their types."],
      from_parent?: [
        type: :boolean,
        default: false,
        doc:
          "In a member of a family: the event goes to the family root's event of the same name, not to the caller."
      ],
      doc: [type: :string, doc: "Documentation for the event."]
    ]
  }

  @slot %Entity{
    name: :slot,
    describe:
      "A slot. The default slot is `:inner_block`; `<:slot>` renders it, `<:slot name=\"x\">` renders `:x`.",
    examples: [~s(slot :leading, doc: "Content before the text.")],
    target: D.Slot,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The slot name."],
      required?: [type: :boolean, default: false, doc: "When true, the caller must fill it."],
      arg: [
        type: :any,
        doc:
          "The type of the value the slot gets (`<:slot name=\"item\" arg={item}>`), which the caller names with `:let`."
      ],
      entry: [
        type: :keyword_list,
        doc:
          "The typed attributes of each entry (`entry: [id: :string, label: :string]`): the caller passes many entries (`<:col id=\"name\">`), the template reads them as a list (`:for={c <- col}`) and renders one with `<:slot name=\"col\" entry={c} arg={row}>`. Solid takes a list of objects, each with its content as `children`."
      ],
      texts: [
        type: {:list, :atom},
        default: [],
        doc:
          "The string attributes of `entry` that are texts of the interface (`texts: [:label]`), as a prop's `text?`."
      ],
      doc: [type: :string, doc: "Documentation for the slot."]
    ]
  }

  @collection %Entity{
    name: :collection,
    describe: """
    A list of records, such as the rows of a table. It is a prop of the
    component: a list of maps of `shape`, keyed by `key`, with the caller's
    own fields unless `open false`. The template renders it with a
    `:for` keyed by the key (`:for={row <- rows} :key={row.id}`), which
    Solid renders as a keyed `<For>`.

    LiveView takes a list or a stream (`@streams.rows`), unless the layout
    reads every item (`whole true`, such as a calendar's days). With a
    stream, the parent of the `:for` is `phx-update="stream"` with an id,
    and each item has the stream's DOM id. The template then reads the collection only in its
    `:for`. `item_slot` names a slot that renders an item, which gets the
    item (`<:row :let={row}>` in LiveView, `row={(row) => ...}` in Solid).
    """,
    examples: [
      """
      collection :rows do
        doc "The rows, in order."
        key :id
        shape id: :string, label: :string
        whole false
        item_slot :row
      end
      """
    ],
    target: D.Collection,
    args: [:name],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The prop that takes the records, such as `:rows`."
      ],
      doc: [type: :string, doc: "Documentation for the prop."],
      key: [
        type: :atom,
        default: :id,
        doc: "The field that tells the records apart: a string, id or integer of `shape`."
      ],
      shape: [
        type: :any,
        required: true,
        doc:
          "The fields that the component reads, by name and type, such as `[id: :string, label: :string, menu: {:optional, {:list, @entry}}]`, or a map type (`{:map, fields}`, `{:map, fields, open: true}`), which also says whether it is open."
      ],
      open: [
        type: :boolean,
        default: true,
        doc:
          "When true, a record may have more fields than `shape` (the caller's own, which the slots get). Solid makes the component generic over it. A map type as the `shape` says it itself."
      ],
      whole: [
        type: :boolean,
        default: false,
        doc:
          "When true, the layout reads every item (a calendar, a Gantt chart, a tree), so LiveView takes only a list. When false, LiveView takes a stream too, and the template reads the collection only in its `:for`."
      ],
      item_slot: [
        type: :atom,
        doc: "A slot that renders an item and gets it, such as `:row`."
      ],
      item_doc: [type: :string, doc: "Documentation for the `item_slot`."]
    ]
  }

  @list_value %Entity{
    name: :list_value,
    describe: """
    A value of a list that the component owns and shows, such as a
    filter, a sort, a page or a selection: what the caller keeps and
    reads (a template extension binds it, `:as="f"`, and a read takes
    it). It names where the value is: a prop (`prop:`), the fields of the
    items of a list prop (`prop:` and `fields:`) or of the entries of a
    slot with entries (`slot:` and `fields:`); and the events that change
    it: `event:`, the one that sends the new value, and `events:`, others
    that ask the caller to change it. A page also names its size (`size:`)
    and the total (`total:`). Every name is checked against the
    component's props, slots and events.
    """,
    examples: [
      "list_value :sort, prop: :value, event: :change",
      "list_value :page, prop: :page, size: :page_size, total: :page_count, event: :page, events: [:previous, :next]",
      "list_value :sort, slot: :col, fields: [:sort, :sort_position, :nils], event: :sort"
    ],
    target: D.ListValue,
    args: [:name],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "What the value is, such as `:filter`, `:sort`, `:page` or `:selection`."
      ],
      prop: [type: :atom, doc: "The prop that holds the value."],
      slot: [type: :atom, doc: "The slot with entries whose entries hold the value."],
      fields: [
        type: {:list, :atom},
        default: [],
        doc:
          "With `prop:` (a list of maps) or `slot:`, the fields of each item or entry that hold the value, such as `[:selected]`."
      ],
      event: [type: :atom, doc: "The event that sends the new value."],
      events: [
        type: {:list, :atom},
        default: [],
        doc: "Other events that ask the caller to change the value, such as `[:clear_all]`."
      ],
      size: [type: :atom, doc: "The prop of the page size (a page)."],
      total: [type: :atom, doc: "The prop of the total, such as the number of pages (a page)."],
      doc: [type: :string, doc: "What the value is."]
    ]
  }

  @navigation %Entity{
    name: :navigation,
    describe: """
    The component navigates: its `prop:` takes a URL (a link's `href`),
    or its `event:` is what the caller binds to open another page (a
    button's `click`). A template extension fills it (`:to=...`). At most
    one per component.
    """,
    examples: ["navigation prop: :href", "navigation event: :click"],
    target: D.Navigation,
    schema: [
      prop: [type: :atom, doc: "The string prop of the URL."],
      event: [type: :atom, doc: "The event that opens the page."]
    ]
  }

  @lanes %Entity{
    name: :lanes,
    describe: """
    The component groups its records into lanes, such as a board's
    columns: the name is the prop (or collection) of the lanes. `event:` is the event
    that moves a record to another lane. `rows:` is the prop of the
    swimlanes, rows across the lanes, each with its own lanes of cards.
    `add_row:` is the event that adds a row, `row_search:` the event of the
    search that finds one and `row_options:` the prop of its results. The
    lanes that the user manages: `add_lane:` adds one (a name),
    `rename_lane:` renames one (`lane`, `name`; a lane's `editing` shows its
    input), `cancel_rename:` leaves the name, `move_lane:` moves one before
    or after another, and `lane_menu:` is an item of a lane's menu (`lane`,
    `item`; each lane's `menu` lists the items). `load_more:` is the event
    that asks for more records of a lane (`lane`), when a lane has more
    than it shows.
    """,
    examples: [
      "lanes :lanes, event: :move_card",
      "lanes :lanes, event: :move_card, rows: :rows",
      "lanes :lanes, event: :move_card, load_more: :load_more",
      "lanes :lanes, event: :move_card, rows: :rows, add_row: :add_row, row_search: :row_search, row_options: :row_options",
      "lanes :lanes, event: :move_card, add_lane: :add_lane, rename_lane: :rename_lane, cancel_rename: :cancel_rename, move_lane: :move_lane, lane_menu: :lane_menu"
    ],
    target: D.Lanes,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The prop (or collection) of the lanes."],
      event: [type: :atom, doc: "The event that moves a record between lanes."],
      rows: [type: :atom, doc: "The prop of the swimlanes: rows across the lanes."],
      add_row: [type: :atom, doc: "The event that adds a row (with `rows`)."],
      row_search: [type: :atom, doc: "The event of the search for a row to add."],
      row_options: [type: :atom, doc: "The prop of the results of that search."],
      add_lane: [type: :atom, doc: "The event that adds a lane, with its name."],
      rename_lane: [type: :atom, doc: "The event that renames a lane."],
      cancel_rename: [type: :atom, doc: "The event that leaves a lane's name unchanged."],
      move_lane: [type: :atom, doc: "The event that moves a lane before or after another."],
      lane_menu: [type: :atom, doc: "The event of an item of a lane's menu."],
      load_more: [type: :atom, doc: "The event that asks for more records of a lane (`lane`)."]
    ]
  }

  @presence %Entity{
    name: :presence,
    describe: """
    Inside a `reorder` or a `range`: the component supports showing other
    users' moves and sending its own. Its name is the boolean prop that
    turns it on; off (the prop's default, false), the component sends
    nothing and the template shows nothing. The app owns the presence (its
    channel, its key): it turns the events into presence updates and
    passes back the other users only.

    A reorder's items move by its `emit`, and their drops are lines between
    items; a range's items move by `move` (the event of a moved item, whose
    action carries the moves), and their drops are a new start and end.
    """,
    examples: [
      """
      presence :presence do
        moving :moving
        drops :remote_drops
        pick_up :pick_up
        put_down :put_down
        drop_target :drop_target
        label :moving_label
      end
      """,
      """
      presence :presence do
        move :move
        moving :moving
        drops :remote_drops
        pick_up :pick_up
        put_down :put_down
        drop_target :drop_target
        label :moving_label
      end
      """
    ],
    target: D.Presence,
    args: [:prop],
    schema: [
      prop: [
        type: :atom,
        required: true,
        doc: "The boolean prop (default false) that turns presence on."
      ],
      move: [
        type: :atom,
        doc:
          "In a `range`, required: the event `{id, start, end}` that moves an item; its action carries the moves. Not in a `reorder`, whose items move by its `emit`."
      ],
      moving: [
        type: :atom,
        doc:
          "Required. The prop of the items that other users hold, `[%{id, user}]` with `user: %{id, name, initials}`."
      ],
      drops: [
        type: :atom,
        doc:
          "The prop of where their items would drop. In a `reorder`, `[%{id, target, position, group, user}]` (`group` with `groups`): a line before or after `target`, or at the end of `group`. In a `range`, `[%{id, start, end, user}]`: the new start and end."
      ],
      pick_up: [
        type: :atom,
        doc: "Required. The event `{id}`, sent while on, when a move starts."
      ],
      put_down: [
        type: :atom,
        doc: "Required. The event `{id}`, sent when a move ends (a drop or a cancel)."
      ],
      drop_target: [
        type: :atom,
        doc:
          "The event sent when the drop place changes (not on every pointer move): in a `reorder`, `{id, target, position}` (and `group` with `groups`); in a `range`, `{id, start, end}`."
      ],
      label: [
        type: :atom,
        doc:
          "A string prop: the text beside the mover's initials on an item that another user moves (\"Moving\"). Nil or empty shows the initials only."
      ]
    ]
  }

  @range %Entity{
    name: :range,
    describe: """
    The component shows a range of dates: the name is the prop that holds
    the shown range (or the day it shows around, when there is no range
    prop). `event` asks for another range, `period` is the prop of the
    range's span or scale (`:day`, `:week`, `:month`), and `date` the
    prop of the day it shows (a calendar's), which the caller keeps.

    The moves of other users: a `presence` block, as a `reorder`'s, with
    the `move` event of an item.
    """,
    examples: [
      "range :range, event: :range, period: :zoom",
      "range :range, event: :range, period: :period, date: :date",
      """
      range :range do
        event :range
        period :zoom

        presence :presence do
          move :move
          moving :moving
          drops :remote_drops
          pick_up :pick_up
          put_down :put_down
          drop_target :drop_target
          label :moving_label
        end
      end
      """
    ],
    target: D.Range,
    args: [:name],
    entities: [presence: [@presence]],
    singleton_entity_keys: [:presence],
    schema: [
      name: [type: :atom, required: true, doc: "The prop of the shown range or day."],
      event: [type: :atom, doc: "The event that asks for another range."],
      period: [type: :atom, doc: "The prop of the span or the scale."],
      date: [type: :atom, doc: "The prop of the day that the component shows."]
    ]
  }

  @edit_presence %Entity{
    name: :presence,
    describe: """
    Inside an `editable`: the component shows who else edits the record,
    and blocks Edit while someone does. Its name is the boolean prop that
    turns it on; off (the prop's default, false), the component sends
    nothing and shows nothing. The app owns the presence: it sends `start`
    and `stop` to the other users and passes back the others who edit
    (`editors`).
    """,
    examples: [
      """
      presence :presence do
        editors :editors
        start :start_edit
        stop :stop_edit
      end
      """
    ],
    target: D.EditPresence,
    args: [:prop],
    schema: [
      prop: [
        type: :atom,
        required: true,
        doc: "The boolean prop (default false) that turns presence on."
      ],
      editors: [
        type: :atom,
        required: true,
        doc:
          "The prop of the other users who edit the record, `[%{id, name, initials}]`: while it is not empty, Edit is blocked."
      ],
      start: [
        type: :atom,
        required: true,
        doc: "The event, without detail, sent while on when the user starts editing."
      ],
      stop: [
        type: :atom,
        required: true,
        doc: "The event, without detail, sent while on when the user stops (a save or a cancel)."
      ]
    ]
  }

  @editable %Entity{
    name: :editable,
    describe: """
    The component shows a record and edits it in place: the name is the
    boolean prop of its mode, which the caller holds (true while it
    edits). `edit:` is the event that asks to edit, `save:` the event of
    Save (the form's submit) and `cancel:` the event of Cancel. `busy:` is
    the boolean prop of a save in flight, `errors:` the prop of the form's
    errors (`{:list, :string}`), `notice:` the string prop of a notice
    (someone else changed the record) and `reload:` the event of its
    Reload. An app that fills it (a template extension) handles the events
    and sets the props.

    The others who edit the record: a `presence` block, with the
    `editors` prop and the `start` and `stop` events.
    """,
    examples: [
      "editable :editing, edit: :edit, save: :save, cancel: :cancel",
      """
      editable :editing do
        edit :edit
        save :save
        cancel :cancel
        busy :busy
        errors :errors
        notice :notice
        reload :reload

        presence :presence do
          editors :editors
          start :start_edit
          stop :stop_edit
        end
      end
      """
    ],
    target: D.Editable,
    args: [:name],
    entities: [presence: [@edit_presence]],
    singleton_entity_keys: [:presence],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The boolean prop of the mode: true while editing."
      ],
      edit: [type: :atom, required: true, doc: "The event, without detail, that asks to edit."],
      save: [type: :atom, required: true, doc: "The event, without detail, of Save."],
      cancel: [type: :atom, required: true, doc: "The event, without detail, of Cancel."],
      busy: [type: :atom, doc: "The boolean prop of a save in flight."],
      errors: [type: :atom, doc: "The prop of the form's errors, `{:list, :string}`."],
      notice: [
        type: :atom,
        doc: "The string prop of a notice, such as a change that someone else made."
      ],
      reload: [
        type: :atom,
        doc: "The event, without detail, of the notice's Reload: show the record as it is now."
      ]
    ]
  }

  @measure %Entity{
    name: :measure,
    describe: """
    The component shows a measure of its records, such as a chart: the
    name is the prop of the measured value, `by:` the prop that groups it.
    """,
    examples: ["measure :value, by: :by"],
    target: D.Measure,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The prop of the measured value."],
      by: [type: :atom, doc: "The prop that the measure is grouped by."]
    ]
  }

  @fragment %Entity{
    name: :fragment,
    describe:
      "Template nodes that render where `<.name />` names them. A fragment reads the props of its component, and its own `args`, which each call passes (`<.group node={child} />`); a fragment may render itself. A fragment may render in several places: its parts are one part each wherever it renders, as an element's in a `:for`.",
    examples: [
      ~s(fragment :content, ~PYRO"<span :part=\\"label\\">{label}</span>"),
      ~s(fragment :group, ~PYRO"<li>{node.label}</li>", args: [node: {:map, [label: :string]}])
    ],
    target: D.Fragment,
    args: [:name, :template],
    schema: [
      name: [type: :atom, required: true, doc: "The fragment name."],
      template: [type: {:struct, Pyro.Template}, required: true, doc: "The `~PYRO` nodes."],
      args: [
        type: :keyword_list,
        default: [],
        doc:
          "The values that each call passes, by name and type, such as `[node: {:map, [id: :string]}]`. The template reads them by name."
      ]
    ]
  }

  @custom_property %Entity{
    name: :custom_property,
    describe: "A public styling value that apps can override and themes can set.",
    target: D.CustomProperty,
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "The property name, in snake_case."],
      type: [
        type: {:one_of, [:length, :color, :number, :percentage, :time, :string]},
        required: true,
        doc: "The value type."
      ],
      description: [type: :string, doc: "A one-line summary."],
      guide: [type: :string, doc: "When and how to change it."],
      themeable?: [type: :boolean, default: false, doc: "When true, themes can set it."]
    ]
  }

  @matrix %Entity{
    name: :matrix,
    describe: "Expands a story to one capture for each combination.",
    examples: ["matrix variant: [:variant, :intent], theme: [:light, :dark]"],
    target: D.Matrix,
    schema: [
      story: [type: :atom, default: :default, doc: "The base story."],
      variant: [type: {:wrap_list, :atom}, default: [], doc: "Enum props to expand."],
      theme: [type: {:wrap_list, :atom}, default: [], doc: "Themes."],
      props: [type: :keyword_list, default: [], doc: "Other props, each with a list of values."]
    ]
  }

  @check_root %Entity{
    name: :root,
    describe: "The root has this tag and these attributes.",
    target: D.Check,
    auto_set_fields: [kind: :root],
    schema: [
      tag: [type: :atom, doc: "The tag, such as `:button`."],
      attrs: [
        type: :keyword_list,
        default: [],
        doc: "Attributes and their values; `true` is an empty attribute."
      ]
    ]
  }

  @check_attr %Entity{
    name: :attr,
    describe: "The root has the attribute with the value.",
    target: D.Check,
    args: [:name, :value],
    auto_set_fields: [kind: :attr],
    schema: [
      name: [type: :atom, required: true, doc: "The attribute, in snake_case (`:aria_pressed`)."],
      value: [type: :any, required: true, doc: "The value; `true` is an empty attribute."]
    ]
  }

  @check_no_attr %Entity{
    name: :no_attr,
    describe: "The root does not have the attribute.",
    target: D.Check,
    args: [:name],
    auto_set_fields: [kind: :no_attr],
    schema: [name: [type: :atom, required: true, doc: "The attribute."]]
  }

  @check_part %Entity{
    name: :part,
    describe: "The part is rendered.",
    target: D.Check,
    args: [:name],
    auto_set_fields: [kind: :part],
    schema: [name: [type: :atom, required: true, doc: "The part."]]
  }

  @check_no_part %Entity{
    name: :no_part,
    describe: "The part is not rendered.",
    target: D.Check,
    args: [:name],
    auto_set_fields: [kind: :no_part],
    schema: [name: [type: :atom, required: true, doc: "The part."]]
  }

  @check_text %Entity{
    name: :text,
    describe: "The text of the part.",
    target: D.Check,
    args: [:name, :value],
    auto_set_fields: [kind: :text],
    schema: [
      name: [type: :atom, required: true, doc: "The part."],
      value: [type: :string, required: true, doc: "Its text, with whitespace collapsed."]
    ]
  }

  @check_component %Entity{
    name: :renders,
    describe: "A nested component's root is rendered.",
    target: D.Check,
    args: [:module],
    auto_set_fields: [kind: :component],
    schema: [module: [type: :atom, required: true, doc: "The component module."]]
  }

  @helper_arg %Entity{
    name: :arg,
    describe: "A value that the helper takes, in the order of the call.",
    examples: [~s(arg :name, :string)],
    target: D.HelperArg,
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "The argument's name, in snake_case."],
      type: [type: :any, required: true, doc: "Its type."]
    ]
  }

  @helper %Entity{
    name: :helper,
    describe: """
    A function that the template calls, written once in `body`, in a
    subset of Elixir (`Pyro.Template.Types`, "Helpers"). The LiveView
    module gets the body as a function, as written; the Solid package gets
    its TypeScript translation (`avatar.helpers.ts`). Each pair in
    `examples` is a test in both targets, so the two agree. Only other
    helpers call a `private?` helper (`defp` in Elixir, not exported in TypeScript)
    and has no examples.
    """,
    examples: [
      """
      helper :initials do
        arg :name, :string
        returns :string
        doc "The first letter of each word."
        examples [{["Ada Lovelace"], "AL"}]

        body do
          name |> String.split(" ", trim: true) |> Enum.map(&hd(String.graphemes(&1))) |> Enum.join()
        end
      end
      """
    ],
    target: D.Helper,
    args: [:name],
    entities: [arguments: [@helper_arg]],
    schema: [
      name: [type: :atom, required: true, doc: "The function name, in snake_case."],
      returns: [type: :any, required: true, doc: "The type of the result."],
      body: [type: :quoted, required: true, doc: "The body, as `body do ... end`."],
      private?: [
        type: :boolean,
        default: false,
        doc: "Called only by other helpers: not callable from the template, and no examples."
      ],
      examples: [
        type: {:list, :any},
        default: [],
        doc: "`{arguments, result}` pairs that both targets must give."
      ],
      doc: [type: :string, doc: "What the function computes."]
    ]
  }

  @check_no_component %Entity{
    name: :no_component,
    describe: "A nested component's root is not rendered.",
    target: D.Check,
    args: [:module],
    auto_set_fields: [kind: :no_component],
    schema: [module: [type: :atom, required: true, doc: "The component module."]]
  }

  @checks [
    @check_root,
    @check_attr,
    @check_no_attr,
    @check_part,
    @check_no_part,
    @check_text,
    @check_component,
    @check_no_component
  ]

  @story %Entity{
    name: :story,
    describe: """
    A story: one configuration of the component, which its conformance
    tests render. The block sets the props and slots, and lists what
    must be true when it renders (`root`, `attr`, `no_attr`, `part`,
    `no_part`, `text`, `renders`, `no_component`).
    """,
    examples: [
      """
      story :busy do
        props busy: true, label: "Saving"
        root attrs: [disabled: true, aria_busy: "true"]
        part :spinner
        no_part :icon
      end
      """
    ],
    target: D.Story,
    args: [:name],
    entities: [checks: @checks],
    schema: [
      name: [type: :atom, required: true, doc: "The story name."],
      description: [type: :string, doc: "What the story shows."],
      locale: [
        type: :string,
        doc:
          "The locale of the messages, such as `\"de\"`. The library's default locale when not set."
      ],
      time_zone: [
        type: :string,
        doc:
          "The time zone of the page (`Pyro.Locale`), an IANA name such as `\"Europe/Berlin\"`. `\"Etc/UTC\"` when not set."
      ],
      handles: [
        type:
          {:list,
           {:or,
            [
              :atom,
              {:tuple,
               [:atom, {:or, [{:tuple, [:atom, :atom]}, {:tuple, [:atom, :atom, :atom]}]}]}
            ]}},
        default: [],
        doc:
          "The events that it handles, for `handled?/1`, such as `[:dismiss]`. `select: {:selected, :id}` also applies the event to a prop, as a caller of a controlled component does: the detail's `id` becomes `selected`. `remove: {:drop, :attachment, :id}` drops the slot entry whose `value` is the detail's `id`, as a caller that removes the entry does."
      ],
      dir: [
        type: {:in, ["ltr", "rtl"]},
        doc: "The text direction of the page, such as `\"rtl\"`. Left to right when not set."
      ],
      frame: [
        type: :string,
        doc:
          "The element that Studio renders around the component, for a member whose root must sit in a parent: `\"ul\"`, `\"ol\"` or `\"menu\"`, around an `<li>` root, or `\"listbox\"` (a `<div role=\"listbox\">`) around an option. The previews, the conformance checks, axe and the behavior specs see the component in it. No frame when not set."
      ],
      props: [type: :keyword_list, default: [], doc: "Prop values."],
      slots: [
        type: :keyword_list,
        default: [],
        doc:
          "Slot content: a string, `{:lorem, words}`, or a list of strings and components (`{Module, props}`, `{Module, props, slots}`, or `{Module, props, slots, handles: [:run]}` for a component whose events the story handles, for its `handled?/1`). In a slot with an argument, `{:arg, :field}` (or `{:arg, [:path, :to]}`) reads it, as text or as a prop."
      ]
    ]
  }

  @expect %Entity{
    name: :expect,
    describe: "An expectation for an input that is not worth a story.",
    examples: [
      """
      expect "a plain button has no toggle state" do
        given label: "Save"
        no_attr :aria_pressed
      end
      """
    ],
    target: D.Expect,
    args: [:name],
    entities: [checks: @checks],
    schema: [
      name: [type: :string, required: true, doc: "What the expectation checks."],
      given: [type: :keyword_list, default: [], doc: "Prop values."],
      handles: [
        type: {:list, :atom},
        default: [],
        doc: "The events that it pretends to handle, for `handled?/1`, such as `[:dismiss]`."
      ],
      slots: [type: :keyword_list, default: [], doc: "Slot content, as in a story."]
    ]
  }

  @state %Entity{
    name: :state,
    describe: """
    A value that the component owns, such as whether a section is open.
    Solid keeps it in a signal; LiveView in a colocated hook. The first
    paint uses the default, and after it the hook owns the attributes
    that read the state. `server?: true` hints that a server-first framework keeps it on
    the server.
    """,
    examples: [~s(state :own_open, :boolean, default: true, doc: "Whether the content shows.")],
    target: D.State,
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "The state name, in snake_case."],
      type: [type: :any, required: true, doc: "Its type: :boolean, :string, :integer or an enum."],
      default: [type: :any, required: true, doc: "Its value before any action."],
      server?: [type: :boolean, default: false, doc: "Kept on the server by LiveView."],
      reset_on: [
        type: {:list, :atom},
        default: [],
        doc:
          "Props whose change sets the state back to its default, such as `[:field]` for a mode of the chosen field."
      ],
      doc: [type: :string, doc: "What the state is."]
    ]
  }

  @action_set %Entity{
    name: :set,
    describe: "Sets a state to the value of an expression.",
    examples: [~s(set :own_open, not own_open)],
    target: D.ActionStep,
    args: [:state, :value],
    auto_set_fields: [kind: :set],
    schema: [
      state: [type: :atom, required: true, doc: "The state."],
      value: [type: :quoted, required: true, doc: "The new value, an expression."]
    ]
  }

  @action_emit %Entity{
    name: :emit,
    describe: "Emits an event of the component, with its detail.",
    examples: [~s(emit :toggle, open: own_open)],
    target: D.ActionStep,
    args: [:event, {:optional, :detail, []}],
    auto_set_fields: [kind: :emit],
    schema: [
      event: [type: :atom, required: true, doc: "The event."],
      detail: [type: :quoted, default: [], doc: "The detail, as `key: expression`."]
    ]
  }

  @step_key [
    type: :quoted,
    doc:
      "The key of one element of the part, which has `data-key={...}` (a part in a loop), such as `preset.id`."
  ]

  @step_when [
    type: :quoted,
    doc: "A boolean expression: the step runs only when it is true, such as `problem == :field`."
  ]

  @action_focus %Entity{
    name: :focus,
    describe: """
    Moves the focus to a part once the action's state shows. A list of
    parts takes the first that renders and is not hidden. When none is
    there yet (an element that the caller's next render makes, such as a
    new row), the focus moves once that render shows it. A later `focus`
    of the action replaces an earlier one.
    """,
    examples: [
      ~s(focus :add_input),
      ~s(focus :apply, id),
      ~s(focus [:save_open, :apply, :trigger]),
      ~s(focus :value_input, first: true, when: problem == :value)
    ],
    target: D.ActionStep,
    args: [:part, {:optional, :key}],
    auto_set_fields: [kind: :focus],
    schema: [
      part: [
        type: {:or, [:atom, {:list, :atom}]},
        required: true,
        doc: "The part, or a list of parts to try in order."
      ],
      key: @step_key,
      first: [
        type: :boolean,
        default: false,
        doc:
          "Focuses the first control inside the part (an input, a select, a textarea or a button), such as a nested component's."
      ],
      when: @step_when
    ]
  }

  @action_select %Entity{
    name: :select,
    describe: "Moves the focus to a text input part and selects its text, once the state shows.",
    examples: [~s(select :name_input), ~s(select :rename_input, id)],
    target: D.ActionStep,
    args: [:part, {:optional, :key}],
    auto_set_fields: [kind: :select],
    schema: [
      part: [type: :atom, required: true, doc: "The part, an `<input>`."],
      key: @step_key
    ]
  }

  @action_set_value %Entity{
    name: :set_value,
    describe: """
    Sets the value of an `<input>` part and fires its `input` event, so
    its own handlers run (a filter of the options, a cleared problem).
    """,
    examples: [~s(set_value :search, ""), ~s(set_value :rename_input, name, key: id)],
    target: D.ActionStep,
    args: [:part, :value],
    auto_set_fields: [kind: :set_value],
    schema: [
      part: [type: :atom, required: true, doc: "The part, an `<input>`."],
      value: [type: :quoted, required: true, doc: "The new value, a string expression."],
      key: @step_key
    ]
  }

  @action_set_checked %Entity{
    name: :set_checked,
    describe: """
    Checks or unchecks a checkbox part and fires its `input` and `change`
    events. A part that does not render is left alone.
    """,
    examples: [~s(set_checked :interactive_input, true)],
    target: D.ActionStep,
    args: [:part, :value],
    auto_set_fields: [kind: :set_checked],
    schema: [
      part: [type: :atom, required: true, doc: "The part, a checkbox `<input>`."],
      value: [type: :quoted, required: true, doc: "Whether it is checked, a boolean expression."],
      key: @step_key
    ]
  }

  @action_arg %Entity{
    name: :arg,
    describe: """
    A value that the action takes, in the order of the call
    (`:on-click={manage(preset.id)}`). Its steps read it by its name.
    """,
    examples: [~s(arg :id, :string)],
    target: D.HelperArg,
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "The argument's name, in snake_case."],
      type: [type: :any, required: true, doc: "Its type."]
    ]
  }

  @action_reset %Entity{
    name: :reset,
    describe: "Resets a form part to the values that it rendered with (`form.reset()`).",
    examples: [~s(reset :add_form)],
    target: D.ActionStep,
    args: [:part],
    auto_set_fields: [kind: :reset],
    schema: [part: [type: :atom, required: true, doc: "The part, a `<form>`."]]
  }

  @action_guard %Entity{
    name: :guard,
    describe:
      "The steps after it run only when the expression is true, such as an emit of a text that is not empty.",
    examples: [~s(guard String.trim(value_of(:add_input\)\) != "")],
    target: D.ActionStep,
    args: [:value],
    auto_set_fields: [kind: :guard],
    schema: [value: [type: :quoted, required: true, doc: "A boolean expression."]]
  }

  @action %Entity{
    name: :action,
    describe: """
    What an event of the template does to the state: `set`, `emit`,
    `focus`, `select`, `set_value`, `set_checked`, `reset` and `guard`
    steps, in order. A step reads the values that the steps before it set.
    An action may take values (`arg :id, :string`), which the call gives:
    `:on-click={manage(preset.id)}`, `:keys="Enter -> rename(preset.id)"`.

    An expression of a step may
    read the value of an `<input>` part (`value_of(:name_input)`) or
    whether it is checked (`checked_of(:share_input)`). The template binds
    it with `:on-click={toggle()}`, or to a key with `:keys="Escape ->
    back()"` (`Pyro.Keys.Extension`). An action bound to `submit` prevents the
    form's own submit. `focus` and `select` run once the state shows.
    """,
    examples: [
      """
      action :toggle do
        set :own_open, not own_open
        emit :toggle, open: own_open
      end
      """,
      """
      action :close_add do
        reset :add_form
        set :adding, false
        focus :add_button
      end
      """
    ],
    target: D.Action,
    args: [:name],
    entities: [
      arguments: [@action_arg],
      steps: [
        @action_set,
        @action_emit,
        @action_focus,
        @action_select,
        @action_set_value,
        @action_set_checked,
        @action_reset,
        @action_guard
      ]
    ],
    schema: [
      name: [type: :atom, required: true, doc: "The action name, in snake_case."],
      doc: [type: :string, doc: "What the action does."]
    ]
  }

  @controller %Entity{
    name: :controller,
    describe: """
    A TypeScript module beside the source, such as `"toolbar.ts"`. The
    template binds its exported functions (`:on-keydown={controller(:keydown)}`),
    called with the bound element and the event. An exported `update(root)`
    runs after the first paint and after each change of the `props` it
    names. A controller with `props:` or `emits:` gets a context, `{ props,
    emit, js }`, as the last value that each function takes. One without
    them gets `{ js }` when it imports its type (`import type { Context } from
    "./<name>.context"`). With `format: true`, the context also has
    `format`, the page's formats (its locale, time zone and hour cycle):
    Solid's `useFormat()`, and in LiveView what the server writes on the
    root (`data-format`). Solid imports
    the module; LiveView runs it in the component's colocated hook.
    """,
    examples: [
      ~s(controller "popover.ts", props: [:open], emits: [:close]),
      ~s(controller "gantt.ts", emits: [:move], format: true)
    ],
    target: D.Controller,
    args: [:path],
    schema: [
      path: [type: :string, required: true, doc: "The module, relative to the source."],
      props: [
        type: {:list, :atom},
        default: [],
        doc: "The props that the controller reads, in `context.props`."
      ],
      emits: [
        type: {:list, :atom},
        default: [],
        doc: "The events that the controller emits with `context.emit(name, detail)`."
      ],
      format: [
        type: :boolean,
        default: false,
        doc:
          "When true, the context has `format`, the page's formats: `datetimeRange(from, to, options, zone)`, `locale()` and `localZone()`, in the page's locale, time zone and hour cycle."
      ]
    ]
  }

  @reorder %Entity{
    name: :reorder,
    describe: """
    Reordering by a handle (`Pyro.Reorder`), with the keyboard or the
    pointer. A component may have any number, and each sends its own event
    (one of the controller's `emits:`). The generated code runs them all
    around the controller's `mount`, `update` and `unmount`, which do not
    call them. The keyboard moves from the handle
    (Space or Enter picks up, the arrows move, Space or Enter drops, Escape
    cancels). A move sends `emit` with `{id, target, position}` (and
    `group` with `groups`); the caller moves the item.
    """,
    examples: [
      """
      reorder :cards do
        items :card
        handle :handle
        groups :lane
        drag :item
        status :status
        emit :move_card
      end
      """
    ],
    target: D.Reorder,
    args: [:name],
    entities: [presence: [@presence]],
    singleton_entity_keys: [:presence],
    schema: [
      name: [type: :any, required: true, doc: "The reorder's name, such as `:cards`."],
      items: [
        type: :atom,
        doc:
          "Required. The part of the items; each has `data-id`, and `data-label` for the status."
      ],
      handle: [
        type: :atom,
        doc:
          "Required. The part of the handle in an item, a button. An item without a handle does not move."
      ],
      emit: [
        type: :atom,
        doc:
          "Required. The event that a move sends, `{id, target, position}` and `group` with `groups`; it is in the controller's `emits:`."
      ],
      axis: [
        type: :atom,
        default: :y,
        doc: "`:y` or `:x`: the arrows along it move within a list."
      ],
      groups: [
        type: :atom,
        doc:
          "The part of the lists that an item moves between; the arrows across the axis move to the next one."
      ],
      rows: [
        type: :atom,
        doc:
          "With `groups`, the part of the rows that hold the groups (swimlanes): a move sends `row`, the `data-id` of the row of its group, too."
      ],
      drag: [
        type: :atom,
        default: :handle,
        doc:
          "Where a pointer drag starts: `:handle`, `:item` (anywhere on the item but its controls) or a part of the item (anywhere on it but its controls). A press on an item of another reorder inside it belongs to that reorder, and a press without a move of 4px stays a click."
      ],
      status: [
        type: :atom,
        doc:
          "A `role=\"status\"` part whose `data-picked`, `data-moved`, `data-dropped` and `data-cancelled` hold the messages (with `{name}`, `{position}` and `{count}`); without it nothing is announced."
      ],
      nest: [
        type: :boolean,
        default: false,
        doc:
          "When true, items nest (a tree): an item's children are items inside its element. A drop may also go `inside` an item (its last child); while an item is picked up, the arrows along the axis move the drop place among the visible items and the arrows across it change its depth. Not with `groups`."
      ]
    ]
  }

  @roving %Entity{
    name: :roving,
    describe: """
    Roving focus (`Pyro.Roving`): the arrow keys, Home and End move the
    focus among the items of an element. A component may have any number,
    each with its own name. With `tab_stop`, the items are one stop of the
    Tab key (`tabindex` 0 and -1, kept after each render). `layout` says
    how the arrows move. `activate` sends an event for Enter or a click on
    an item, and `past_edge` for an arrow past the first or last item.
    """,
    examples: [
      """
      roving :days do
        on :month
        items :day_button
        tab_stop true
        layout {:grid, 7}
        past_edge :date_change
      end
      """,
      """
      roving :tools do
        items :focusable
      end
      """
    ],
    target: D.Roving,
    args: [:name],
    schema: [
      name: [type: :any, required: true, doc: "The roving's name, such as `:days`."],
      on: [
        type: :atom,
        default: :root,
        doc: "The part (or `:root`) that holds the items and takes their keys."
      ],
      items: [
        type: {:wrap_list, :atom},
        default: :focusable,
        doc:
          "The part of the items (or a list of parts), a family's member slot, or `:focusable` (the focusable elements). With `tab_stop`, an item that is not a control needs a `tabindex` (`tabindex=\"-1\"`), and a `:cells` item `role=\"gridcell\"`."
      ],
      layout: [
        type: :any,
        default: :list,
        doc:
          "`:list`, `:grid` (rows of the measured width), `{:grid, n}`, `:lanes` (the items' parents side by side), `:cells` (the items' parents are rows) or `:tree`."
      ],
      orientation: [
        type: {:in, [:auto, :horizontal, :vertical, :both]},
        default: :auto,
        doc:
          "A `:list`'s arrows: `:auto` (the `on` element's `aria-orientation`, horizontal unless it says vertical), `:horizontal`, `:vertical` or `:both`."
      ],
      wrap: [
        type: :boolean,
        default: true,
        doc: "A `:list` moves from the last item to the first."
      ],
      page: [type: :pos_integer, doc: "Page Up and Page Down move by this many rows (or items)."],
      tab_stop: [
        type: :boolean,
        default: false,
        doc:
          "The items are one Tab stop: the one that had the focus, else the current one (`aria-current`, `aria-selected=\"true\"`, `data-current`), else the first."
      ],
      typeahead: [
        type: :boolean,
        default: false,
        doc:
          "A printable key moves to the next item whose text (or `data-label`) starts with the keys typed in the last half second."
      ],
      click_on_focus: [
        type: :boolean,
        default: false,
        doc:
          "Moving to an item clicks it (a tab list's automatic activation), unless it is a link or an ancestor has `data-activation=\"manual\"`."
      ],
      activate: [
        type: :atom,
        doc:
          "An event with `id: :string`: Enter on an item, or a click on it that is not on another control or a text selection, sends the `data-id` of the item (or of its nearest ancestor with one)."
      ],
      past_edge: [
        type: :atom,
        doc:
          "An event that an arrow past the first or last item sends instead of stopping. With one `:string` detail key, the items' `data-<key>` are ISO days, and the key gets the day that the arrow would reach."
      ],
      expand: [
        type: :atom,
        doc:
          "`:tree` only: the event with `id: :string, expanded: :boolean` that Right (on a closed item) and Left (on an open one) send."
      ]
    ]
  }

  @active_descendant %Entity{
    name: :active_descendant,
    describe: """
    An active option by `aria-activedescendant` (`Pyro.ActiveDescendant`).
    The focus stays in a control (a search input, or the list itself).
    The keys and the pointer move the active option of a list, which the
    control names. The name is the list's part.
    """,
    examples: [
      """
      active_descendant :results do
        control :input
        wrap true
        page 8
        choose :run
      end
      """
    ],
    target: D.ActiveDescendant,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The list's part, such as `:results`."],
      control: [
        type: :atom,
        doc:
          "The part that keeps the focus and gets `aria-activedescendant`, such as a search input. The list itself, when not set."
      ],
      options: [
        type: :atom,
        doc:
          "The options' part, each with `data-value`. The list's `role=\"option\"` elements (a nested component's too), when not set."
      ],
      wrap: [type: :boolean, default: false, doc: "Down on the last option goes to the first."],
      page: [type: :pos_integer, doc: "Page Down and Page Up move by this many options."],
      reset: [
        type: {:in, [:first, :selected, :none]},
        default: :first,
        doc:
          "New options make the first active (`:first`), keep the active one or else the first selected one (`:selected`), or keep the active one only (`:none`)."
      ],
      typeahead: [
        type: :boolean,
        default: false,
        doc:
          "A printable key moves to the next option whose text starts with it (not in a text field)."
      ],
      filter: [
        type: :atom,
        doc: "A text input part whose value hides the options that do not contain it."
      ],
      choose: [
        type: :atom,
        doc:
          "An event with `id: :string`, or an action that takes one string: Enter or a click on an option sends (or runs it with) its `data-value`."
      ],
      empty: [
        type: :atom,
        doc: "A part that shows only while no option shows, such as \"No match\" under a filter."
      ],
      selection_follows: [
        type: :boolean,
        default: false,
        doc: "The active option is also `aria-selected=\"true\"` (a palette or a single choice)."
      ]
    ]
  }

  @popover %Entity{
    name: :popover,
    describe: """
    A popover that the caller can own (`Pyro.Toggle`): `on:` a part with
    the `popover` attribute (or `:root`). A boolean `open:` prop shows and
    hides it, and each close (Escape, a press outside, another popover)
    sends `dismiss:`. A `trigger:` that is not a `popovertarget` button,
    such as a combobox's input, gets `aria-expanded` from the panel.
    """,
    examples: ["popover on: :panel, open: :open, dismiss: :close, trigger: :trigger"],
    target: D.Popover,
    schema: [
      on: [type: :atom, default: :root, doc: "The part with `popover`, or `:root`."],
      open: [
        type: :atom,
        doc: "A boolean prop that shows the popover. Without it, the browser alone."
      ],
      dismiss: [type: :atom, doc: "An event, without a detail, that each close sends."],
      trigger: [
        type: :atom,
        doc:
          "A part whose `aria-expanded` follows the popover (a `popovertarget` button's is derived)."
      ]
    ]
  }

  @keep_focus %Entity{
    name: :keep_focus,
    describe: """
    Keeps the focus when the caller removes the focused item of a list
    (`Pyro.KeepFocus`). The item that took its place takes it, else the
    one before, else `fallback`. The name is the list's part; its items are its
    element children, keyed by `data-value`.
    """,
    examples: [
      """
      keep_focus :chips do
        focus :body
        fallback :add
        previous false
      end
      """
    ],
    target: D.KeepFocus,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The list's part, such as `:chips`."],
      focus: [
        type: :atom,
        doc:
          "The part in each item that takes the focus, a nested component's too (such as a chip's `:body`). The item, when not set."
      ],
      fallback: [
        type: :atom,
        doc: "The part that takes the focus when no item does. The list, when not set."
      ],
      previous: [
        type: :boolean,
        default: true,
        doc: "Without a next item, the item before takes the focus."
      ]
    ]
  }

  @describe %Entity{
    name: :describe,
    describe: """
    A part described by another (`Pyro.Describe`), such as a control and
    its error. `by` gets an id, and `on` gets `aria-describedby` while `by`
    renders (its `:if`, or the negation of its `hidden={...}`). The id is
    `id_of(by)`. `key:` adds an item's key, for a part in a loop or in a
    fragment that renders once for each item. `base:` starts the id with a
    value that the component gets (a family member's ids).
    """,
    examples: [
      "describe :name_input, by: :name_error, invalid: true",
      "describe :field_select, by: :condition_error, key: node.id, invalid: true",
      "describe :body, by: :error, base: base <> \"-\" <> value"
    ],
    target: D.Describe,
    args: [:on],
    schema: [
      on: [type: :atom, required: true, doc: "The described part (any number of elements)."],
      by: [type: :atom, required: true, doc: "The part whose text describes it (one element)."],
      key: [
        type: :quoted,
        doc: "An item's key, a string expression: the id is `id_of(by) <> \"-\" <> key`."
      ],
      base: [
        type: :quoted,
        doc: "The start of the id, a string expression: the id is `base <> \"-<by>\"`."
      ],
      invalid: [
        type: :boolean,
        default: false,
        doc: "`on` is also `aria-invalid=\"true\"` while `by` renders."
      ]
    ]
  }

  @zoom_keys %Entity{
    name: :zoom_keys,
    describe: """
    + and − step a zoom (`Pyro.ZoomKeys`). The name is an enum prop whose
    values go from the finest level to the coarsest. An event sends the next
    level, in a detail key of the prop's name. The event has the name of
    the prop, unless `event:` names another. + on a focused element of
    `items` sends the finer level, − the coarser one.
    """,
    examples: [
      """
      zoom_keys :zoom do
        items [:open, :bar_open]
      end
      """
    ],
    target: D.ZoomKeys,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The enum prop of the zoom, such as `:zoom`."],
      items: [
        type: {:wrap_list, :atom},
        required: true,
        doc: "The parts whose keys zoom, such as the events' buttons."
      ],
      event: [
        type: :atom,
        doc:
          "The event, with the detail `[<name>: <the prop's enum>]`. The event of the prop's name, when not set."
      ]
    ]
  }

  @scroll_range %Entity{
    name: :scroll_range,
    describe: """
    The days to load when the user scrolls near an end of a horizontal axis
    (`Pyro.ScrollRange`). The name is an event with `start` and `end` (ISO
    days). `on` is the part that scrolls, with `data-start` (the ISO day at
    its start edge) and `data-px` (the width of a day in pixels).
    """,
    examples: [
      """
      scroll_range :range do
        on :scroll
      end
      """
    ],
    target: D.ScrollRange,
    args: [:name],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The event, with `detail: [start: :string, end: :string]`."
      ],
      on: [type: :atom, required: true, doc: "The part that scrolls the axis."],
      margin: [
        type: :pos_integer,
        default: 7,
        doc: "How near an end (in days) a scroll asks for more days."
      ],
      debounce: [
        type: :pos_integer,
        default: 300,
        doc: "The pause after the last scroll, in milliseconds, before the event."
      ]
    ]
  }

  @zoned %Entity{
    name: :zoned,
    describe: """
    A date-time input that keeps a canonical value and lets the browser
    show it (`Pyro.Zoned`). The name is a hidden `<input>` part, which
    carries the canonical value under the form's name. `control` is the
    visible `datetime-local` part, with no `name` and no `value`. It
    shows the wall time of the value in `time_zone` (nil: the page's).

    A value is a UTC instant (`2026-11-22T08:30:00Z`), or a naive
    date-time when the `kind` prop is `:naive`, shown as written. An edit
    of the control sends each `emit` event (`:input`, `:change`) with
    `detail: [value: :string]`, the canonical value. A wall time in a DST
    gap moves forward; an ambiguous one takes the earlier offset.
    In LiveView, the root's hook fills the control (`phx-update="ignore"`)
    on mount and after each render. It writes the hidden input on each
    edit. In Solid, the control is controlled.
    """,
    examples: [
      """
      zoned :canonical do
        value :value
        control :control
        time_zone :time_zone
        kind :kind
        emit :input
      end
      """
    ],
    target: D.Zoned,
    args: [:name],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The hidden `<input>` part that carries the canonical value."
      ],
      value: [type: :atom, required: true, doc: "The string prop of the canonical value."],
      control: [
        type: :atom,
        required: true,
        doc: "The `<input type=\"datetime-local\">` part that the user edits."
      ],
      time_zone: [
        type: :atom,
        doc:
          "The string prop of the IANA zone of the wall time. Without it (or when it is nil), the page's zone (`Pyro.Locale`), in the server's first render and in the browser."
      ],
      kind: [
        type: :atom,
        doc: "The enum prop whose `:naive` makes the value a naive date-time, never shifted."
      ],
      emit: [
        type: {:wrap_list, :atom},
        default: [],
        doc:
          "The events, `:input` and `:change`, sent on the control's native events with the canonical value."
      ]
    ]
  }

  @field %Entity{
    name: :field,
    describe: """
    The field of an input (`Pyro.Field`). The children of the root go into
    the `frame`, with the label, the `required` mark, `hide_label`, the
    `description` slot and the `errors`. The control `on` gets its `id`,
    `aria-invalid` and `aria-describedby`. The component declares `label`
    and `errors`, and may declare `required`, `hide_label` and a
    `description` slot, which the frame then takes. With `view:`, the
    input gets a `view` prop, and shows its value as text (`display`)
    in the `view` component while it is true: a form in view mode.
    `display` and `masked` are expressions of the template, written as a
    helper's `body` is, in a `do` block.
    """,
    examples: [
      "field :control, frame: Pyro.Components.Field",
      "field :control, frame: Pyro.Components.Field, inline: true",
      "field :options, frame: Pyro.Components.Field, group: true",
      "field :control, frame: Pyro.Components.Field, also: [:suffix]",
      "field :control, frame: Pyro.Components.Field, view: Pyro.Components.Value",
      """
      field :control do
        frame Pyro.Components.Field
        inline true
        view Pyro.Components.Value

        display do
          if checked, do: msg(:yes), else: msg(:no)
        end
      end
      """
    ],
    target: D.Field,
    args: [:on],
    schema: [
      on: [type: :atom, required: true, doc: "The control's part: its id is the field's."],
      frame: [
        type: :atom,
        required: true,
        doc: "The frame component, such as `Pyro.Components.Field`."
      ],
      describe: [
        type: :atom,
        doc:
          "The part that gets `aria-describedby`, when it is not the control (a button that stands for a hidden file input)."
      ],
      inline: [
        type: :boolean,
        default: false,
        doc: "The label follows the control, as for a checkbox or a switch."
      ],
      group: [
        type: :boolean,
        default: false,
        doc:
          "The frame is a `<fieldset>`, described by the help text and the errors, around a group of controls."
      ],
      also: [
        type: {:list, :atom},
        default: [],
        doc:
          "The parts that also describe the control, such as a unit after the value: each gets its id, and `aria-describedby` names it while it renders."
      ],
      view: [
        type: :atom,
        doc:
          "The component that shows the value in view mode, such as `Pyro.Components.Value`. With it, the input has a boolean prop `view`: while it is true, the input shows its value as text, with the same label and width, instead of the control."
      ],
      display: [
        type: :quoted,
        doc:
          "With `view`, the text of the value in view mode, an expression of the template: `display do format(value, :date, style: :medium) end`. The default is the string prop `value`."
      ],
      masked: [
        type: :quoted,
        doc:
          "With `view`, an expression that is true when the value is hidden in view mode, such as a password: `masked do type == :password end`."
      ]
    ]
  }

  @announce %Entity{
    name: :announce,
    describe: """
    A live region on a part, as `Pyro.Components.LiveRegion` writes it:
    `role="status"` with `aria-live="polite"`, or `role="alert"` with
    `aria-live="assertive"`. It also gets `aria-atomic="true"`, so
    assistive technology reads the whole text each time it changes.
    """,
    examples: ["announce :status", "announce :error, politeness: :assertive"],
    target: D.Announce,
    args: [:name],
    schema: [
      name: [type: :atom, required: true, doc: "The part, an element of the template."],
      politeness: [
        type: {:in, [:polite, :assertive]},
        default: :polite,
        doc: "`:polite` waits for a pause (a status); `:assertive` interrupts (an alert)."
      ]
    ]
  }

  @focus_on_mount %Entity{
    name: :focus_on_mount,
    describe: """
    Moves the focus to a part after the component's first render, on both
    targets, while `when:` holds: the field of an editor that opens in a
    popover. A list of parts takes the first that renders and is not
    hidden; of several `focus_on_mount`, the last whose `when:` holds
    wins. Unlike `autofocus`, it waits until the part shows (a popover
    that opens with the component).
    """,
    examples: [
      "focus_on_mount :search, when: field == nil",
      "focus_on_mount :operator, when: field != nil"
    ],
    target: D.FocusOnMount,
    args: [:part],
    schema: [
      part: [
        type: {:or, [:atom, {:list, :atom}]},
        required: true,
        doc: "The part, or a list of parts to try in order."
      ],
      first: [
        type: :boolean,
        default: false,
        doc:
          "Focuses the first control inside the part (an input, a select, a textarea or a button), such as a nested component's."
      ],
      when: [
        type: :quoted,
        doc:
          "A boolean expression of the props and the state: the focus moves only when it is true."
      ]
    ]
  }

  @disclosure %Entity{
    name: :disclosure,
    describe: """
    A `<details>` that the caller can own (`Pyro.Toggle`). A new `open:`
    from the caller opens or closes it. Only the user's own opens and
    closes send `toggle:` with `open: :boolean`, so a caller that renders
    on `toggle` does not loop.
    """,
    examples: ["disclosure on: :details, open: :open, toggle: :toggle"],
    target: D.Disclosure,
    schema: [
      on: [type: :atom, required: true, doc: "The `<details>` part."],
      open: [type: :atom, default: :open, doc: "The boolean prop that opens it."],
      toggle: [type: :atom, doc: "An event with `detail: [open: :boolean]`."]
    ]
  }

  @slide %Entity{
    name: :slide,
    describe:
      "Inside a `motion`: an item whose place changed slides there from its old place; a pointer drop slides from where the preview was. `slide` alone takes the defaults.",
    examples: ["slide", "slide do\n  duration :base\n  easing :standard\nend"],
    target: D.Slide,
    schema: [
      duration: [
        type: :atom,
        default: :base,
        doc:
          "A duration of the design, such as `:fast`, `:base` or `:slow`. A theme's `--<prefix>-motion-slide-duration` overrides it."
      ],
      easing: [
        type: :atom,
        default: :standard,
        doc: "An easing of the design. A theme's `--<prefix>-motion-slide-easing` overrides it."
      ]
    ]
  }

  @flash %Entity{
    name: :flash,
    describe:
      "Inside a `motion`: an item that another user moved glows after its slide (with reduced motion, a short static highlight).",
    examples: ["flash do\n  moved :moved\nend"],
    target: D.Flash,
    schema: [
      moved: [
        type: :atom,
        doc:
          "Required. The prop `[%{id, at}]`: a new `at` (a counter or a time) for an id flashes it, so an item can flash twice. The controller reads it."
      ],
      duration: [
        type: :atom,
        default: :slow,
        doc:
          "A duration of the design. A theme's `--<prefix>-motion-flash-duration` overrides it."
      ],
      color: [
        type: :atom,
        default: :info,
        doc:
          "A color role of the design: the glow's color (`--_motion-flash`, its accent). A theme's `--<prefix>-motion-flash` overrides it."
      ]
    ]
  }

  @motion %Entity{
    name: :motion,
    describe: """
    How the items of a keyed list move (`Pyro.Motion`). An item slides to
    a new place (after a reorder, a new item, a filter). It lifts while the
    user holds it, and flashes when another user moves it. A component may
    have any number. The generated code runs them all around the
    controller's `mount`, `update` and `unmount`, after the controller's
    own, so a slide measures what it changed. The emitter adds the default rules
    for `[data-lifted]` and the flash to the component's stylesheet, which
    the component's own rules restyle.
    """,
    examples: [
      """
      motion :cards do
        items :card
        within :lanes
        lift :tilt
        slide
        flash do
          moved :moved
        end
      end
      """
    ],
    target: D.Motion,
    args: [:name],
    entities: [slide: [@slide], flash: [@flash]],
    singleton_entity_keys: [:slide, :flash],
    schema: [
      name: [type: :atom, required: true, doc: "The motion's name, such as `:cards`."],
      items: [
        type: :atom,
        doc: "Required. The part of the items, keyed by `data-id`."
      ],
      within: [
        type: :atom,
        default: :root,
        doc:
          "The part (or `:root`) whose content the places are measured in: a scroll of the page, of that box or of a list inside it is not a move."
      ],
      lift: [
        type: :atom,
        default: :none,
        doc:
          "`:tilt` (about 2deg, a 1.02 scale and the floating shadow), `:raise` (the scale and the shadow) or `:none`: the look of an item while it is picked up (`data-lifted`, by a reorder of the same items: the pointer's preview and a keyboard pick-up)."
      ]
    ]
  }

  @message %Entity{
    name: :message,
    describe: """
    A string of the component's UI, in English, which `msg(:key)` reads in
    the template. It is MessageFormat 2: plain text, variables
    (`"Page {$page :integer}"`, `msg(:page, page: n)`) and plurals
    (`".match {$count :integer}\\none {{...}}\\n* {{...}}"`). The
    library's PO files translate it. Their `msgctxt` is the component's
    name and their `msgid` the text, so two messages of a component never
    share a text. LiveView reads them with Gettext, Solid with the generated
    `messages.<locale>.ts` and an app's catalog from `Pyro.Locale.Plug`.
    """,
    examples: [~s(message :dismiss, "Dismiss", doc: "The accessible name of the dismiss button.")],
    target: D.Message,
    args: [:key, :text],
    schema: [
      key: [type: :atom, required: true, doc: "The key, in snake_case."],
      text: [type: :string, required: true, doc: "The English text."],
      doc: [type: :string, doc: "Where the text appears, for translators."]
    ]
  }

  @member %Entity{
    name: :member,
    describe: """
    A member of the family: a component that the caller puts inside this
    one, such as a Tab in Tabs. `as` names the slot that holds the members;
    `<:slot name="tab" />` renders them. LiveView callers write slot
    entries (`<:tab value="a">A</:tab>`); Solid callers write the member
    components as children.
    """,
    examples: [~s(member Pyro.Components.Tab, as: :tab)],
    target: D.Member,
    args: [:module],
    schema: [
      module: [type: :atom, required: true, doc: "The member component."],
      as: [type: :atom, required: true, doc: "The slot of the members, such as `:tab`."]
    ]
  }

  @provide %Entity{
    name: :provide,
    describe: """
    A value that the members read with `from_parent`, an expression of this
    component. LiveView passes it to each member; Solid puts it in the
    family's context.
    """,
    examples: [~s(provide :selected, selected)],
    target: D.Provide,
    args: [:name, :value],
    schema: [
      name: [type: :atom, required: true, doc: "The name that the members read."],
      value: [type: :quoted, required: true, doc: "The value, an expression."]
    ]
  }

  @family %Section{
    name: :family,
    describe: "The members of a family root and what it gives them.",
    entities: [@member, @provide]
  }

  @from_parent %Entity{
    name: :from_parent,
    describe: """
    A value that a member takes from its family root's `provide`, read in
    the template as a prop. A caller does not set it.
    """,
    examples: [~s(from_parent :selected, {:optional, :string})],
    target: D.FromParent,
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "The name, as the root provides it."],
      type: [type: :any, required: true, doc: "Its type; `{:optional, t}` may be nil."],
      doc: [type: :string, doc: "What the value is."]
    ]
  }

  @messages %Section{
    name: :messages,
    describe: "The strings of the component's UI, which `msg(:key)` reads.",
    entities: [@message]
  }

  @stories %Section{
    name: :stories,
    describe: "Stories for Studio, the MCP server and the conformance tests.",
    entities: [@story, @matrix]
  }

  @target_doc "The element: `part: :toggle` (the first such part, or with `where: [data_day: \"2026-11-12\"]` the first with these attributes), `root: true`, `text: \"Edit\"` (the innermost element with the text), `label: \"Next\"` (by its `aria-label`), a family member by its value, such as `tab: \"batches\"` (the member slot `:tab`), or a slotted component by its value, `in: {Pyro.Components.Toast, \"saved\"}`, alone (its root) or with its `part:`."

  @step_focus %Entity{
    name: :focus,
    describe: "Moves the focus to an element.",
    examples: [~s(focus tab: "overview")],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :focus],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_click %Entity{
    name: :click,
    describe:
      "Clicks an element with the mouse. With `outside: true`, it clicks immediately left of the element, near its top, such as on a modal dialog's backdrop.",
    examples: [~s(click part: :toggle), ~s(click part: :panel, outside: true)],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :click],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_hover %Entity{
    name: :hover,
    describe: "Moves the mouse over an element, and leaves it there.",
    examples: [~s(hover in: {Pyro.Components.Toast, "saved"})],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :hover],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_drag %Entity{
    name: :drag,
    describe: """
    Presses the mouse on an element and moves it, in small steps, to the
    element `to:` (its center, or the point `at: {x, y}` of it, as
    fractions of its width and height), and keeps the button down: the
    next steps see the drag, such as the place it would drop. `drop` ends
    it.
    """,
    examples: [
      ~s(drag text: "Mash in", to: [label: "November 19, 2026, no events"]),
      ~s(drag part: :event, to: [part: :hours], at: {0.5, 0.25})
    ],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :drag],
    schema: [
      target: [
        type: :keyword_list,
        required: true,
        doc: "The element, then `to:` (an element) and maybe `at:`."
      ]
    ]
  }

  @step_drop %Entity{
    name: :drop,
    describe: """
    Moves the mouse of a `drag` to an element (its center, or the point
    `at: {x, y}` of it, as fractions of its width and height) and releases
    the button there.
    """,
    examples: [
      ~s(drop label: "November 19, 2026, no events"),
      ~s(drop part: :hours, at: {0.5, 0.25})
    ],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :drop],
    schema: [
      target: [type: :keyword_list, required: true, doc: "The element, then maybe `at:`."]
    ]
  }

  @step_wait %Entity{
    name: :wait,
    describe: "Waits, such as for a timer that must not run out.",
    examples: [~s(wait 1500)],
    target: D.Step,
    args: [:ms],
    auto_set_fields: [kind: :wait],
    schema: [ms: [type: :pos_integer, required: true, doc: "The time, in milliseconds."]]
  }

  @step_press %Entity{
    name: :press,
    describe:
      "Presses a key on the focused element, such as `\"ArrowRight\"` or `\"Shift+Tab\"`.",
    examples: [~s(press "ArrowRight")],
    target: D.Step,
    args: [:key],
    auto_set_fields: [kind: :press],
    schema: [key: [type: :string, required: true, doc: "The key, as Playwright names it."]]
  }

  @step_focused %Entity{
    name: :focused,
    describe: "The element has the focus.",
    examples: [~s(focused tab: "batches")],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :focused],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_not_emitted %Entity{
    name: :not_emitted,
    describe:
      "The component did not send the event since the last `emitted`, such as for a disabled item.",
    examples: [~s(not_emitted :select)],
    target: D.Step,
    args: [:event],
    auto_set_fields: [kind: :not_emitted],
    schema: [event: [type: :atom, required: true, doc: "The event."]]
  }

  @step_attrs %Entity{
    name: :attrs,
    describe: """
    The element has these attributes: the element's key first, then the
    attributes in snake_case; `true` is an empty attribute, `nil` a missing
    one.
    """,
    examples: [~s(attrs part: :trigger, aria_expanded: "true")],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :attrs],
    schema: [
      target: [type: :keyword_list, required: true, doc: "The element, then the attributes."]
    ]
  }

  @step_property %Entity{
    name: :property,
    describe: """
    The element's DOM properties have these values. The element's key comes
    first, then the properties, such as a control's `checked` or `value`
    after a change that the caller did not take.
    """,
    examples: [~s(property part: :control, checked: false)],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :property],
    schema: [
      target: [type: :keyword_list, required: true, doc: "The element, then the properties."]
    ]
  }

  @step_open %Entity{
    name: :open,
    describe:
      "The element's popover or `<details>` (the element, or the closest around it) is open.",
    examples: [~s(open text: "Batches")],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :open],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_closed %Entity{
    name: :closed,
    describe:
      "The element's popover or `<details>` (the element, or the closest around it) is closed.",
    examples: [~s(closed text: "Batches")],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :closed],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_visible %Entity{
    name: :visible,
    describe:
      "The element shows on the page (`checkVisibility()`), such as a button that only a narrow screen shows.",
    examples: [~s(visible part: :back)],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :visible],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_not_visible %Entity{
    name: :not_visible,
    describe:
      "The element does not show on the page: it is not rendered, or it or a box around it is hidden, such as by `display: none`.",
    examples: [~s(not_visible part: :close)],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :not_visible],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_in_view %Entity{
    name: :in_view,
    describe:
      "The element is on the screen and on top: its center and the start of it (in the writing direction) are in the viewport, not clipped by a box around it and not covered, such as by a sticky header.",
    examples: [~s(in_view part: :bar_label)],
    target: D.Step,
    args: [:target],
    auto_set_fields: [kind: :in_view],
    schema: [target: [type: :keyword_list, required: true, doc: @target_doc]]
  }

  @step_selection %Entity{
    name: :selection,
    describe:
      "The page's selected text is this, such as `\"\"` (nothing selected) during or after a drag.",
    examples: [~s(selection "")],
    target: D.Step,
    args: [:key],
    auto_set_fields: [kind: :selection],
    schema: [key: [type: :string, required: true, doc: "The selected text."]]
  }

  @step_set_props %Entity{
    name: :set_props,
    describe: """
    Renders the component again with these props merged into the story's,
    as a caller that changes its props does. The component updates; it
    does not mount again.
    """,
    examples: [~s(set_props open: false)],
    target: D.Step,
    args: [:props],
    auto_set_fields: [kind: :set_props],
    schema: [props: [type: :keyword_list, required: true, doc: "The prop values."]]
  }

  @step_emitted %Entity{
    name: :emitted,
    describe: "The component sent the event, with this detail, since the last `emitted`.",
    examples: [~s(emitted :select, id: "batches")],
    target: D.Step,
    args: [:event, {:optional, :detail, []}],
    auto_set_fields: [kind: :emitted],
    schema: [
      event: [type: :atom, required: true, doc: "The event."],
      detail: [type: :keyword_list, default: [], doc: "The detail."]
    ]
  }

  @behavior_spec %Entity{
    name: :behavior,
    describe: """
    A behavior spec: steps on a story's first cell, run in Studio's
    Chromium in every target (`mix test --include browser` in Studio).
    `viewport` sets the size of the page, for a narrow screen's layout.
    """,
    examples: [
      """
      behavior "arrows move and select" do
        story :default
        focus tab: "overview"
        press "ArrowRight"
        focused tab: "batches"
        emitted :select, id: "batches"
      end
      """
    ],
    target: D.Behavior,
    args: [:name],
    entities: [
      steps: [
        @step_focus,
        @step_click,
        @step_hover,
        @step_drag,
        @step_drop,
        @step_wait,
        @step_press,
        @step_focused,
        @step_set_props,
        @step_emitted,
        @step_not_emitted,
        @step_attrs,
        @step_property,
        @step_open,
        @step_closed,
        @step_visible,
        @step_not_visible,
        @step_in_view,
        @step_selection
      ]
    ],
    schema: [
      name: [type: :string, required: true, doc: "What the spec checks."],
      story: [type: :atom, default: :default, doc: "The story whose first cell it runs on."],
      viewport: [
        type: {:tuple, [:pos_integer, :pos_integer]},
        doc:
          "The width and height of the page, in CSS pixels, such as `{390, 844}` for a phone: the spec sees the component at that size (a narrow screen's layout). 1280 by 720 when not set."
      ]
    ]
  }

  @conformance %Section{
    name: :conformance,
    describe: "Expectations for inputs that are not worth a story, and behavior specs.",
    entities: [@expect, @behavior_spec]
  }

  @component %Section{
    name: :component,
    describe: "The contract and template of a component.",
    # A package on top of Pyro may add entities (`Spark.Dsl.Patch.AddEntity`),
    # such as a page's `authorize_with` in pyro_maniac.
    patchable?: true,
    sections: [@family, @messages, @stories, @conformance],
    entities: [
      @prop,
      @collection,
      @event,
      @slot,
      @fragment,
      @helper,
      @state,
      @action,
      @controller,
      @reorder,
      @motion,
      @roving,
      @active_descendant,
      @popover,
      @disclosure,
      @keep_focus,
      @focus_on_mount,
      @zoom_keys,
      @scroll_range,
      @zoned,
      @field,
      @list_value,
      @navigation,
      @lanes,
      @range,
      @editable,
      @measure,
      @describe,
      @announce,
      @from_parent,
      @custom_property
    ],
    schema: [
      name: [
        type: :atom,
        required: true,
        doc: "The component name. The root class is the library prefix plus this name."
      ],
      description: [type: :string, doc: "A one-line summary."],
      guide: [type: :string, doc: "Detailed guidance, in Markdown."],
      route: [
        type: :string,
        doc:
          "The URL path of a page, such as `\"/batches/:id\"`: the component is a page of its app. Each `:param` is a string prop (declared or not), which the template also reads as `param(:id)`. The module exports `route/0`."
      ],
      title: [type: :string, doc: "The title of a page (one with a `route`)."],
      template: [type: {:struct, Pyro.Template}, doc: "The `~PYRO` template."],
      style: [type: :any, doc: "The `~CSS` stylesheet of the component."],
      composite?: [
        type: :boolean,
        default: false,
        doc:
          "When true, the root is not one native control or element, so Solid takes only the declared props plus `class` and `ref`. LiveView takes the global attributes either way."
      ],
      focus_part: [type: :atom, doc: "The part that takes focus. The root, when not set."],
      member_of: [
        type: :atom,
        doc:
          "The family root that this component is a member of, such as `Pyro.Components.Tabs`. It is used only inside it."
      ],
      modal: [
        type: :keyword_list,
        doc:
          "A modal dialog (`Pyro.Modal`): `on:` the `<dialog>` part (or `:root`), `open:` the boolean prop that shows it (`:open`), `dismiss:` the event that Escape and a press on the backdrop send, with the detail `reason` (`:dismiss`)."
      ],
      read_only: [
        type: :atom,
        doc:
          "A read-only guard: the boolean prop (`:read_only`) that makes the component's own checkboxes, radios and selects (each with a `:part`) keep their value. While it is true, a click does not change a box or a radio, and a select takes no key but Tab and no press of the pointer. Solid guards in the elements' handlers; LiveView in the hook."
      ],
      picker: [
        type: :atom,
        doc:
          "The part, a button beside a date or time `<input>` (in the same parent), whose press focuses the input and opens the browser's picker (`showPicker()`), unless the input is disabled or read-only (`Pyro.Picker`)."
      ],
      form_field: [
        type: :keyword_list,
        doc:
          "An input of a LiveView form: a LiveView-only `field` attr (`field={@form[:email]}`) fills `id` and the props it names: `name:` (a string), `value:` (the field's value), `checked:` (a boolean, from a checkbox's value), `errors:` (`{:list, :string}`, the changeset's errors once the field is used, interpolated). `multiple: true` adds `[]` to the name. Solid has no `field`."
      ],
      concept_defaults: [
        type: :keyword_list,
        default: [],
        doc:
          "The defaults of the props that a concept adds, for this component, such as `[variant: :ghost]`. The design's first value is the default otherwise."
      ],
      propagate: [
        type: {:wrap_list, :atom},
        default: [],
        doc: "Inherited CSS properties that may flow into slots and nested components."
      ]
    ]
  }

  @transformers [Pyro.Component.Transformers.BuildIR]

  use Spark.Dsl.Extension, sections: [@component], transformers: @transformers
end
