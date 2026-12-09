defmodule Pyro.IR do
  @moduledoc """
  The intermediate representation (IR) that every emitter reads.

  A final transformer turns the DSL state of each component into one
  `Pyro.IR.Component` struct. Emitters and framework adapters read only
  these structs and never read Spark state. The IR is a public API and
  follows semantic versioning.

  ## Versions

  `version/0` is the major version of the IR shape, and
  `Pyro.IR.Library` carries it as `ir_version`. A break is anything that an
  adapter written for the old shape can read wrongly or crash on: a struct
  or field that is removed or renamed, a field whose type or meaning
  changes, and a new kind of template node or typed expression node. A new
  field with a default that keeps the old meaning is not a break.

  Version 7 starts the shape again for the `~PYRO` templates and the typed
  expressions (`Pyro.Template`, `Pyro.Template.Typed`), with the control as
  the root, native events and conformance expectations. Custom elements,
  shadow DOM, placement, state, actions, controllers, helpers, messages and
  families are not in it; they come back, one component group at a time.
  """

  @version 7

  @doc "The version of the IR shape."
  def version, do: @version
end

defmodule Pyro.IR.Library do
  @moduledoc """
  The full input of an emitter: the library settings, the design and every
  component. `locales` and `default_locale` name the locales of the
  messages, and `translations` holds them for each locale but the default:
  `%{locale => %{{msgctxt, msgid} => msgstr}}` (`Pyro.Library.Info.translations/3`).
  `functions` are the library's Expr function modules (`Pyro.Expr.Function`),
  which its packages carry with the built-ins.
  """
  @enforce_keys [:module, :prefix, :design, :components]
  defstruct [
    :module,
    :prefix,
    :design,
    :description,
    :guide,
    :npm_scope,
    :version,
    components: [],
    frameworks: [],
    css_functions: :expand,
    locales: ["en"],
    default_locale: "en",
    messages_path: "priv/gettext",
    translations: %{},
    functions: [],
    ir_version: Pyro.IR.version()
  ]

  @doc """
  The npm name of a generated package, such as `:solid`.

      iex> Pyro.IR.Library.package(%Pyro.IR.Library{module: nil, prefix: "acme", design: nil, components: []}, :solid)
      "@acme/solid"
  """
  def package(%__MODULE__{npm_scope: scope, prefix: prefix}, kind),
    do: "#{scope || "@#{prefix}"}/#{kind}"
end

defmodule Pyro.IR.Component do
  @moduledoc """
  The contract and template of one component.

  `template` holds the root nodes of the `~PYRO` template, with typed
  expressions (`Pyro.Template`). `fragments` maps each fragment name to its
  `Pyro.IR.Fragment`. `root_class` is the class of the root element, such
  as `pyro-button`. `root_tags` lists the tags that the root can have
  (`["button"]`, or `["a"]` for a link): a component whose root is one native
  element forwards the native attributes (`native_root`).
  """
  @enforce_keys [:module, :name]
  defstruct [
    :module,
    :name,
    :root_class,
    :description,
    :guide,
    :file,
    :line,
    :design,
    :style,
    :focus_part,
    native_root: false,
    root_tags: [],
    props: [],
    events: [],
    slots: [],
    parts: [],
    concepts: [],
    custom_properties: [],
    template: [],
    fragments: %{},
    stories: [],
    expectations: [],
    # Behavior specs: `[%{name:, story:, viewport:, steps: [map]}]`
    # (`behavior`); `viewport` is `{width, height}` or nil.
    behaviors: [],
    propagate: [],
    uses_components: [],
    # Every key that the component takes while the focus is in it: its
    # `:keys`, `roving`, `active_descendant` and `zoom_keys`, and those of
    # the components in its template: `[%{keys: text, help: text | nil,
    # component: module}]` (`Pyro.Keys.Extension` checks the commands
    # against them).
    keys: [],
    uses_icons: false,
    root_style: false,
    # Roving focus: `%{rovings: [%{name:, fun:, on:, ...}], source:}`, one
    # module for all, or nil (`Pyro.Roving`).
    roving: nil,
    # Active options by `aria-activedescendant`: `%{actives: [%{name:,
    # fun:, control:, ...}], source:}`, or nil (`Pyro.ActiveDescendant`).
    active_descendant: nil,
    # Popovers and disclosures that the caller can own: `%{toggles:
    # [%{kind:, on:, fun:, open:, ...}], source:}`, or nil (`Pyro.Toggle`).
    toggles: nil,
    # Kept focus in lists whose items the caller removes: `%{keeps:
    # [%{name:, fun:, list:, focus:, fallback:, previous:}], source:}`, or
    # nil (`Pyro.KeepFocus`).
    keep_focus: nil,
    # + and − on a zoom: `%{zooms: [%{name:, fun:, prop:, event:, levels:,
    # items:}], source:}`, or nil (`Pyro.ZoomKeys`).
    zoom_keys: nil,
    # The days to load near an end of an axis: `%{ranges: [%{name:, fun:,
    # on:, margin:, debounce:}], source:}`, or nil (`Pyro.ScrollRange`).
    scroll_range: nil,
    # A date-time input with a canonical value: `%{name: hidden part,
    # control:, value: prop, time_zone: prop | nil, kind: prop | nil,
    # emits: [%{event:, native:}], source:}`, or nil (`Pyro.Zoned`).
    zoned: nil,
    # The ISO-day functions (`Pyro.Dates`), `%{source:}`, when a
    # `scroll_range` or the controller needs them, or nil.
    dates: nil,
    # Reordering by a handle: `%{reorders: [%{name:, items:, handle:, emit:,
    # groups:, presence:}], source:}`, one module for all, which the
    # controller runs, or nil (`Pyro.Reorder`).
    reorder: nil,
    # Motion: `%{motions: [%{name:, items:, within:, lift:, slide:, flash:}],
    # source:, style:}`, which the controller runs, or nil (`Pyro.Motion`).
    motion: nil,
    # A modal dialog: `%{on: :root | part, open: prop, dismiss: event,
    # source: typescript}`, or nil (`Pyro.Modal`).
    modal: nil,
    # A read-only guard (`read_only`): `%{prop:, controls: [%{part:,
    # select?:}]}`, the boolean prop and the guarded checkboxes, radios and
    # selects, or nil.
    read_only: nil,
    # The part that opens a date or time input's picker (`picker`):
    # `%{on: part, source: typescript}`, or nil (`Pyro.Picker`).
    picker: nil,
    # An input of a LiveView form (`form_field`): `%{name:, value:,
    # checked:, errors:, multiple:}`, the props that `field` fills, or nil.
    form_field: nil,
    # The root classes of the nested components whose slots hold this
    # component's parts: its style reaches into them.
    transparent: [],
    # A family root: `%{members: [%{module:, as:}], provides: [{name, typed}]}`,
    # or nil. A member: the root's module in `member_of`; its `from_parent`
    # values are props with `source: :parent`.
    family: nil,
    member_of: nil,
    # The controller: `%{path:, source:, exports: [atom], props:, emits:,
    # all?:, format?:, context?:}`, or nil.
    controller: nil,
    # True when the template names the id of a part (`id_of/1`).
    uses_id: false,
    # The open map of the props (`{:map, fields, open: true}`), typed as a
    # map, or nil: Solid makes the component generic over it.
    open_map: nil,
    # The lists of records (`collection`): `[%Pyro.IR.Collection{}]`. Each
    # is also a prop of the same name, and its `item_slot` a slot.
    collections: [],
    # What template extensions fill (`Pyro.Component.Info`): the list
    # values (`[%Pyro.IR.ListValue{}]`), the navigation
    # (`%Pyro.IR.Navigation{}` or nil), the lanes, the date ranges and the
    # measures (`[%Pyro.IR.Lanes{}]`, `[%Pyro.IR.Range{}]`,
    # `[%Pyro.IR.Measure{}]`).
    list_values: [],
    navigation: nil,
    lanes: [],
    ranges: [],
    measures: [],
    # The component that edits a record in place (`editable`):
    # `%Pyro.IR.Editable{}` or nil.
    editable: nil,
    # The fields that the template reads of each prop that is a map or a
    # list of maps, through the components it passes the value to: `%{prop
    # => [path]}`, a path a list of field names (`[:recipe, :name]`). See
    # `Pyro.Template.Types.reads/3`.
    prop_reads: %{},
    # The app module of an app component (`Pyro.App`), or nil for a
    # library component.
    app: nil,
    # A page: its URL path (`"/batches/:id"`), the names of its params
    # (each a string prop), and its title; nil, [] and nil otherwise.
    route: nil,
    route_params: [],
    title: nil,
    # The events that the LiveView render pushes with a detail made in the
    # render, for a component without its template (`Pyro.Manifest`); nil
    # reads them from the template (`Pyro.Template.Types.pushed_events/1`).
    pushed_events: nil,
    helpers: [],
    messages: [],
    states: [],
    actions: [],
    # The action that runs after the first render (`focus_on_mount`), or nil.
    mount: nil
  ]
end

defmodule Pyro.IR.State do
  @moduledoc """
  A state of a component (`state` in the DSL): its type, its `default`,
  `server?`, and the props whose change sets it back to its default
  (`reset_on`).
  """
  defstruct [:name, :type, :default, :doc, :location, server?: false, reset_on: []]
end

defmodule Pyro.IR.Action do
  @moduledoc """
  An action: its `args` (`[{name, type}]`, read in the steps as
  parameters) and its `steps` in order: `{:set, state, typed}`, `{:emit,
  event, [{key, typed}]}`, `{:guard, typed}`, `{:reset, part}`, `{:focus,
  %{parts: [part], key: typed | nil, first: boolean, when: typed | nil}}`,
  `{:select, %{parts: [part], key: typed | nil, first: false, when: nil}}`
  and `{:set_value, %{part:, key:, value: typed, prop: "value" | "checked"}}`.
  A step reads the values that the steps before it set.
  """
  defstruct [:name, :doc, :location, steps: [], args: []]
end

defmodule Pyro.IR.Message do
  @moduledoc """
  A string of a component's UI (`message` in the DSL): its `key`, its
  English `text` in the Gettext form (the `msgid`, `"Page %{page}"`), its
  MessageFormat 2 `source`, its `variables` (`[{name, type}]`) and a `doc`
  for translators. A plural has `plural: {count_variable, [{category,
  text}]}`, and `text` is its `other` text.
  """
  defstruct [:key, :text, :source, :doc, :location, :plural, variables: []]
end

defmodule Pyro.IR.Helper do
  @moduledoc """
  A `helper` of a component: a function that the template calls, with its
  arguments (`args`, names in order), their types (`params`), the type of
  its result (`returns`), and the `{arguments, result}` examples that both
  targets test. `body` is the quoted Elixir as the author wrote it, which
  the LiveView module prints as a function; `typed` is its typed tree
  (`Pyro.Template.Types.helper/2`), which the Solid emitter lowers to
  TypeScript. A `private?` helper is called only by other helpers.
  """
  defstruct [
    :name,
    :params,
    :returns,
    :doc,
    :location,
    :body,
    :typed,
    args: [],
    examples: [],
    private?: false
  ]
end

defmodule Pyro.IR.Prop do
  @moduledoc """
  A prop. `type` is `:string`, `:boolean`, `:integer`, `:float`, `:icon`,
  `:id`, `{:enum, [atom]}`, `{:list, type}` or `{:map, fields}`. A prop
  without a default and not required is optional: `nil` in LiveView,
  `undefined` in Solid.

  `attribute` is the `data-*` attribute of a reflected prop, such as
  `"data-size"`, or `nil`. `live_view` is `:link` for the target of a link
  that LiveView renders with `<.link>`. `source` is `:concept` for the
  `variant` and `intent` props that a concept adds. `text` is true for a
  string that is a text of the interface (`text?: true`), which a template
  extension may translate (`c:Pyro.Template.Extension.text/3`).

  `declared` is the type as written when a template extension resolved it
  (`prop :batch, MyApp.Batch`, `Pyro.Template.Extension.prop_type/2`), or
  nil. The template is typed with the whole resolved type, and `type` is
  then the part of it that the component reads (its `prop_reads`), which
  is what a caller passes.
  """
  defstruct [
    :name,
    :type,
    :default,
    :doc,
    :guide,
    :attribute,
    :live_view,
    :location,
    :declared,
    required: false,
    reflect: false,
    text: false,
    source: :declared
  ]

  @doc "True when the prop can be missing: no default and not required."
  def optional?(%__MODULE__{required: true}), do: false
  def optional?(%__MODULE__{default: nil}), do: true
  def optional?(_), do: false
end

defmodule Pyro.IR.Collection do
  @moduledoc """
  A list of records (`collection` in the DSL). `name` is its prop, whose
  type is `{:list, item}`; `item` is the typed map of a record. `key` is the
  field that tells the records apart, which every `:for` over it keys by.
  A collection that is not `whole` may be a LiveView stream: its `:for`
  renders each item with the stream's DOM id, in a parent that is
  `phx-update="stream"` (`container`, the part). `item_slot` is the slot
  that renders an item, or nil. `item_slots` lists every slot that gets an
  item: the item slot, and each slot whose `arg` is the item's type (a
  DataTable's `col` and `row_actions`). A caller's `:let` in them gets the
  caller's own records when the collection is `open`
  (`Pyro.Template.Types.passed_item/2`).
  """
  defstruct [
    :name,
    :key,
    :item,
    :item_slot,
    :container,
    :location,
    item_slots: [],
    open: true,
    whole: false
  ]

  @doc "The collection whose prop is `name`, in `collections`, or nil."
  def find(collections, name), do: Enum.find(collections, &(&1.name == name))

  @doc "The collection whose items the slot `slot` gets, in `collections`, or nil."
  def of_slot(collections, slot), do: Enum.find(collections, &(slot in &1.item_slots))

  @doc "True when LiveView may take the collection `name` as a stream."
  def streamable?(collections, name) do
    case find(collections, name) do
      %__MODULE__{whole: false} -> true
      _ -> false
    end
  end
end

defmodule Pyro.IR.ListValue do
  @moduledoc """
  A value of a list that a component owns (`list_value`), such as a
  filter, a sort, a page or a selection. `prop` holds it (or, with
  `fields`, those fields of the items of the list prop `prop`); `slot`
  and `fields` name the fields of the entries of a slot with entries that
  hold it. `event` sends the new value; `events` ask the caller to change
  it. `size` and `total` are the props of a page's size and total.
  """
  defstruct [:name, :prop, :slot, :event, :size, :total, :doc, fields: [], events: []]
end

defmodule Pyro.IR.Navigation do
  @moduledoc """
  The navigation of a component (`navigation`): the string `prop` that
  takes a URL, or the `event` that opens a page.
  """
  defstruct [:prop, :event]
end

defmodule Pyro.IR.Lanes do
  @moduledoc """
  The lanes of a component (`lanes`): the collection `name`, the move
  `event`, the prop of the swimlanes (`rows`), or nil, and for a row to add
  its event (`add_row`), the event of its search (`row_search`) and the
  prop of the search's results (`row_options`), or nil; the events of the
  lanes that the user manages (`add_lane`, `rename_lane`, `cancel_rename`,
  `move_lane`, `lane_menu`), or nil; the event that asks for more records
  of a lane (`load_more`), or nil.
  """
  defstruct [
    :name,
    :event,
    :rows,
    :add_row,
    :row_search,
    :row_options,
    :add_lane,
    :rename_lane,
    :cancel_rename,
    :move_lane,
    :lane_menu,
    :load_more
  ]
end

defmodule Pyro.IR.Range do
  @moduledoc """
  A range of dates that a component shows (`range`): the prop `name`, the
  `event` that asks for another range, the `period` prop and the `date`
  prop (the day it shows). `presence` is the moves of other users (its
  `presence` block), or nil: a map of the `prop` that turns them on, the
  `move` event of an item, the `moving` and `drops` props, the `pick_up`,
  `put_down` and `drop_target` events, and the `label` prop (each the
  name, or nil when it is not given), as a reorder's presence is.
  """
  defstruct [:name, :event, :period, :date, :presence]
end

defmodule Pyro.IR.Editable do
  @moduledoc """
  A component that shows a record and edits it in place (`editable`): the
  boolean prop `name` of its mode, the events `edit`, `save` and `cancel`,
  the props `busy`, `errors` and `notice` and the event `reload` (or nil).
  `presence` is the others who
  edit the record (its `presence` block), or nil: a map of the `prop`
  that turns it on, the `editors` prop and the `start` and `stop` events.
  """
  defstruct [:name, :edit, :save, :cancel, :busy, :errors, :notice, :reload, :presence]
end

defmodule Pyro.IR.Measure do
  @moduledoc "A measure that a component shows (`measure`): the value prop `name`, grouped `by`."
  defstruct [:name, :by]
end

defmodule Pyro.IR.Event do
  @moduledoc """
  An event. A `native` event is an event of the root element that passes
  through the framework's own binding (`phx-click`, `onClick`). `on` is
  `{native_event, part}` for a named event that is one native event on a
  part.
  """
  defstruct [:name, :doc, :on, :location, native: false, detail: [], from_parent: false]
end

defmodule Pyro.IR.Slot do
  @moduledoc """
  A slot. The default slot is `:inner_block`. `member` is the member
  component of a family root's member slot (`member Tab, as: :tab`).
  `arg` is the type of the value the slot gets, or nil. `entry` is the
  typed attributes of each entry (`[id: :string]`) of a slot that takes
  many entries (`<:col id="a">`), or nil. `texts` are the entry's string
  attributes that are texts of the interface (as a prop's `text`).
  """
  defstruct [:name, :doc, :member, :arg, :entry, required: false, texts: []]
end

defmodule Pyro.IR.Part do
  @moduledoc """
  A named element of the template, styled with `[part~=\"name\"]`. A
  `shared` part is a name that many elements have (`:part="bone line"`).
  """
  defstruct [
    :name,
    :tag,
    :location,
    shared: false,
    concepts: [],
    contains_slot: false,
    contains_component: false
  ]
end

defmodule Pyro.IR.Concept do
  @moduledoc """
  A concept on the root (`part: nil`) or on a part. Each axis is `nil`
  (the default), `{:prop, name}` or `{:literal, name}`.
  """
  defstruct [:name, :part, variant: nil, intent: nil, size: nil]
end

defmodule Pyro.IR.Fragment do
  @moduledoc """
  A fragment: template nodes that render where `<.name />` names them.
  `reads` lists the props and slots it reads (and `:id` and `{:event,
  name}` for the part ids and the event attrs it uses), which LiveView passes as
  attrs (`{:prop, name}` and `{:slot, name}`).
  """
  # `args` are the fragment's own values, `[{name, type}]`, which each call
  # passes (`<.group node={child} />`).
  defstruct [:name, :location, nodes: [], reads: [], args: []]

  @doc """
  What typed `nodes` read, as `reads` holds it, through the fragments that
  they call (`%{name => %Pyro.IR.Fragment{}}`): for a fragment of a
  template outside a component (`Pyro.Emitter.LiveView.template_heex/2`).
  """
  def reads(nodes, fragments), do: Pyro.Component.Transformers.BuildIR.reads(nodes, fragments)
end

defmodule Pyro.IR.CustomProperty do
  @moduledoc "A public custom property of a component."
  defstruct [
    :name,
    :type,
    :css_name,
    :description,
    :guide,
    :location,
    :fallback,
    themeable: false
  ]
end

defmodule Pyro.IR.Story do
  @moduledoc """
  A story. `cells` are the captures of the story (themes and matrix
  combinations). `expect` holds the expectations of the story
  (`Pyro.IR.Check`). `locale` is the locale of its messages, or nil for the
  library's default; `time_zone` the zone of the page, or nil for
  `"Etc/UTC"`. `handles` lists the events that it renders with a
  handler, for `handled?/1`. `frame` is the element that Studio renders
  around the component (`"ul"`, `"ol"`, `"menu"` or `"listbox"`, see
  `frames/0`), or nil.
  """
  @frames ~w(ul ol menu listbox)

  @doc """
  The frames that a story can name: the parents of an `<li>` root, and
  `listbox`, the parent of an option.
  """
  def frames, do: @frames

  @doc """
  The tags of a frame: `{open, close}`. A `listbox` is a
  `<div role="listbox">` with a name, as axe requires.

      iex> Pyro.IR.Story.frame_tags("ul")
      {"<ul>", "</ul>"}
      iex> Pyro.IR.Story.frame_tags("listbox")
      {~s(<div role="listbox" aria-label="Options">), "</div>"}
  """
  def frame_tags("listbox"), do: {~s(<div role="listbox" aria-label="Options">), "</div>"}
  def frame_tags(frame) when frame in @frames, do: {"<#{frame}>", "</#{frame}>"}

  defstruct [
    :name,
    :description,
    :locale,
    :time_zone,
    :frame,
    props: %{},
    slots: %{},
    cells: [],
    expect: [],
    handles: [],
    # A controlled story's events: `%{event => {prop, detail_key}}`.
    controls: %{},
    dir: nil
  ]
end

defmodule Pyro.IR.Story.Child do
  @moduledoc """
  A component in the slot content of a story. `handles` lists its events
  that the story renders with a handler, for its `handled?/1`.
  """
  defstruct [:module, :name, props: %{}, slots: %{}, handles: []]
end

defmodule Pyro.IR.Story.Entry do
  @moduledoc """
  An entry of a slot with entries in a story (`{[id: "name"],
  [{:arg, :name}]}`): its attributes and its content.
  """
  defstruct attrs: %{}, content: []
end

defmodule Pyro.IR.Story.Arg do
  @moduledoc """
  A value read from the argument of the slot a story fills (`{:arg,
  :label}`, `{:arg, [:owner, :name]}`): as text in the slot content, or as
  a prop of a component in it. `path` is the fields, in order.
  """
  defstruct path: []

  @doc "Whether slot content reads the slot's argument."
  def used?(%__MODULE__{}), do: true

  def used?(%Pyro.IR.Story.Child{props: props, slots: slots}),
    do: Enum.any?(Map.values(props), &used?/1) or Enum.any?(Map.values(slots), &used?/1)

  def used?(%Pyro.IR.Story.Entry{content: content}), do: used?(content)
  def used?(list) when is_list(list), do: Enum.any?(list, &used?/1)
  def used?(_), do: false
end

defmodule Pyro.IR.Story.Cell do
  @moduledoc "One capture of a story."
  defstruct [:id, :label, :theme, state: :rest, props: %{}]
end

defmodule Pyro.IR.Expectation do
  @moduledoc """
  An expectation for an input that is not worth a story: its name, the
  props (`given`) and slots it renders with, and its checks
  (`Pyro.IR.Check`).
  """
  defstruct [:name, :location, given: %{}, slots: %{}, checks: [], handles: []]
end

defmodule Pyro.IR.Check do
  @moduledoc """
  One check of an expectation, on the rendered DOM:

    * `{:root, tag, attrs}` - the root has the tag (or `nil` for any) and
      the attributes, a map of attribute name to value (`true` for an
      empty attribute)
    * `{:part, name}` and `{:no_part, name}`
    * `{:attr, name, value}` and `{:no_attr, name}` - on the root
    * `{:text, part, text}` - the text of a part
    * `{:component, module}` and `{:no_component, module}` - a nested
      component's root is there, or not
  """
  defstruct [:kind, :args]
end

defmodule Pyro.IR.Names do
  @moduledoc "Name conversions shared by every emitter."

  @doc ~s(Converts `:value_change` or `"aria_invalid"` to `"value-change"` and `"aria-invalid"`.)
  def kebab(name) when is_atom(name), do: name |> Atom.to_string() |> kebab()
  def kebab(name) when is_binary(name), do: String.replace(name, "_", "-")

  @doc """
  Converts `:value_change` to `"valueChange"`. A name with `?`, which is
  not a TypeScript identifier, is a question: `:overdue?` and `:is_open?`
  are `"isOverdue"` and `"isOpen"` (the names AshTypescript's clients give
  such fields in PyroManiac).
  """
  def camel(name) when is_atom(name), do: name |> Atom.to_string() |> camel()

  def camel(name) when is_binary(name) do
    if String.ends_with?(name, "?"),
      do: name |> String.trim_trailing("?") |> question() |> join_camel(),
      else: join_camel(name)
  end

  defp question("is_" <> _ = name), do: name
  defp question(name), do: "is_" <> name

  defp join_camel(name) do
    [head | rest] = String.split(name, ["_", "-"])
    Enum.join([head | Enum.map(rest, &String.capitalize/1)])
  end

  @doc "Converts `:text_field` to `\"TextField\"`."
  def pascal(name) when is_atom(name), do: name |> Atom.to_string() |> Macro.camelize()

  @doc """
  The local under which generated Solid code imports a function of the
  runtime, so that no variable of the template hides it: `"allOf"` is
  `"pyroAllOf"` (`import { allOf as pyroAllOf } from "..."`). A name that
  already has the prefix (`"pyroField"`) stays.
  """
  def pyro(name) when is_binary(name) do
    if pyro?(name),
      do: name,
      else: "pyro" <> String.upcase(String.first(name)) <> String.slice(name, 1..-1//1)
  end

  @doc """
  True for a name of the generated Solid code's own: `pyro`, or `pyro`
  followed by a capital or a digit (`pyroProps`, `pyroAllOf`).
  """
  def pyro?("pyro"), do: true
  def pyro?("pyro" <> rest), do: String.first(rest) =~ ~r/^[A-Z0-9]$/
  def pyro?(_name), do: false

  # The words that strict-mode JavaScript and TypeScript refuse as a name
  # (`(class) => ...`), and `undefined`, which the generated code reads.
  @js_reserved ~w(arguments await break case catch class const continue debugger default
                  delete do else enum eval export extends false finally for function if
                  implements import in instanceof interface let new null package private
                  protected public return static super switch this throw true try typeof
                  undefined var void while with yield)

  @doc """
  The words that a name in JavaScript must not be: the reserved words of
  strict mode (`class`, `new`, `default`, `private`, ...), `arguments`
  and `eval`, and `undefined`.
  """
  def js_reserved, do: @js_reserved

  @doc "True when a camelCase name is one of `js_reserved/0`."
  def js_reserved?(name) when is_binary(name), do: name in @js_reserved
end
