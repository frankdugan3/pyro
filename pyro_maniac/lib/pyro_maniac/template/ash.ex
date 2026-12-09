defmodule PyroManiac.Template.Ash do
  @moduledoc """
  Ash in `~PYRO` templates: a template extension (`Pyro.Template.Extension`)
  whose directives read records through the resources' read actions and
  link to app components. Pyro knows nothing of Ash; this extension
  parses, types and lowers its directives.

      use Pyro.Component, design: "...", template_extensions: [PyroManiac.Template.Ash]

  ## `:read`

  `:read="name <- Resource.action(args) where ... sort ... page ..."`
  (the syntax: `PyroManiac.Template.Ash.Query`) reads a list of records.

    * On a nested component, it fills the component's `collection` prop
      with the records; the component's item slots (`:let`) get them. On a
      component without a `collection` (a Section), the name is the list of
      records for its children and slot entries, as on an element. The
      name of a read that fills a collection is bound in
      the whole template, when no other read takes it, to the read's state:
      `name.rows`, `name.count` (with `page`), `name.loading`,
      `name.refreshing`, `name.error` and `name.has_more`
      (`<Pagination total={batches.count} />`).
    * On an element, the name is the list of records for the element's
      subtree (`<div :read="lines <- {s}.lines"><p :for={l <- lines}>`).

  The source is a read action of the resource (resolved at compile time
  with `Ash.Resource.Info.action/2`; code interfaces play no part) with
  its arguments, by name or in the action's order, or a
  to-many relationship of a record (`{b}.quality_tests`). `where`, `sort`
  and `page` are typed against the resource and checked against its
  surface (`expose`): a field or an action outside it is an error that
  prints the `expose` line to add. The fields to load are inferred from
  what the template reads from the records (`PyroManiac.Template.Ash.Fields`).

  ## `:get`

  `:get="batch <- Batch.read where id == {id}"` reads at most one record:
  a read action whose `where` sets the primary key or an identity with
  `==` (anything else is a compile error). `batch` is the record in the
  element's subtree, which renders once it is found.

  ## `:to` and `:open`

  `:to="BatchPage(id: {b.id}) with f.batch_id == {b.id}"` links to an app
  component with a route (`route/0`), with its route params and, after
  `with`, the values of the target's components by their `:as` names.
  It fills the prop of the component's `navigation` declaration
  (`navigation prop: :href`), or an `<a>`'s `href`. `:open` is `page` (the
  default), `modal` or `drawer`: a modal or a drawer stacks the target over
  the page as a layer (`layer=<url>~modal` in the URL; the runtime's
  `LayerHost` renders it). A link in the rows of a component that a
  `:read` fills, whose param is the row's id (`BatchPage(id: {b.id})`),
  names that read, so the layer has Previous and Next in its rows.

  ## `:url` and `:eager`

  `<Tabs label="Views" :url="tab">` keeps the component's controlled value
  (its `list_value :selected`: a prop and the event that changes it) in
  the URL under `tab`, and binds `tab` (a string) in the whole template;
  without a value in the URL it is the `value` of the component's first
  child (the first tab). A read inside an `:if` (a tab's panel,
  `<div :if={tab == "quality"}>`) runs only while its conditions hold;
  `:eager` on the node with the `:if`, or on the read's node, reads it
  ahead.

  ## `:realtime`, `:presence` and `:navigation`

  `:realtime="create prepend, update replace, destroy remove"` (or
  `reload`) beside a `:read` follows the changes of its resource;
  `<AvatarStack :presence={batch} />` shows the other users on a record,
  `<AvatarStack :presence={:page} />` the other users on the page;
  `<AppShell :navigation={MyAppWeb.Navigation}>` fills the shell's menu
  with the items that the actor may open (`PyroManiac.Template.Ash.Live`).

  ## `:comments`, `:activity` and `:notifications`

  `<Comments :comments={batch} />` shows and writes the comments on a
  record (the comment resource found by a `has_many`, or named:
  `:comments={{batch, MyApp.Comment}}`), `<Timeline :comments={batch} />`
  shows them as events, `<Timeline :activity={batch} />` the record's
  changes (AshPaperTrail versions), its files (AshStorage attachments) and
  its comments, and
  `<Notifications :notifications={{[batch: BatchPage], MyApp.Notification}} />`
  the user's notifications (`PyroManiac.Template.Ash.Collab`).

  ## `:lanes`, `:rows`, `:range` and `:reorder`

  `<KanbanBoard :read="b <- Batch.read" :lanes={:stage}>` groups the
  records into the lanes of the resource's board (`PyroManiac.KanBan`) and
  moves a card with its move action; `<Calendar :read="b <- Batch.read"
  :range={{:brew_date, :package_date}}>` (or one field) reads only the days
  that the component shows, and `:group={:stage}` beside it groups a
  Gantt's rows. On a component with a `:read`, an event may run an action
  on the record of its detail: `:on-move={run(schedule(detail(:id)),
  brew_date: detail(:start))}` (`PyroManiac.Template.Ash.Boards`).
  `:rows={:assignee}` beside `:lanes` splits the lanes into a row for each
  value of a field of the board's `rows` (swimlanes; a card moved into
  another row takes its value). A `:read` of a resource with
  `PyroManiac.Ordering` and a `parent` fills a TreeView's items as a tree;
  `:reorder` on it moves an item before, after or into another with the
  resource's move action.

  ## `:workflow`

  `<Steps label="Status" :workflow={recipe} />` writes a Step for each
  state of the record's state machine (AshStateMachine or AshWorkflow), in
  the order of the main line, with the record's state current
  (`PyroManiac.Template.Ash.Workflow`).

  ## `:call`

  `:call="stats <- Batch.stats"` binds the result of a generic action of
  the app in the whole template (`{stats.late}`, nil until the call
  answers), run through RPC with the actor's scope; it is the escape of the
  caps of grouped numbers (`PyroManiac.Template.Ash.Call`).

  The resources and the targets are aliases of the template's module
  (`alias MyApp.Production.Batch`), or modules.

  ## Built-in commands

  A layer's record navigation (K, J), a form's Save (Mod+S) and a `:url`
  view switcher (V, Shift+V) are commands of the runtime; an app
  `:shortcut` with their keys on a page that has them is an error
  (`PyroManiac.Template.Ash.Commands`).

  ## Functions

  `text(value)` (a value as text: an enum's label, a date formatted) and
  `label(:field)` (a field's label), typed against the resource
  (`PyroManiac.Template.Ash.Functions`).

  ## Prop types

  A prop may be typed by a resource (`prop :batch, MyApp.Batch`): a
  record, with the resource's public fields and relationships
  (`prop_type/1`). A read that passes its records to the component loads
  what the component reads of them (`Pyro.Component.Info.reads/2`).

  A fragment takes the bindings of the directives in its `args` by short
  forms (`prop_types/0`): `{:read, Batch}` (a read's state), `{:filter,
  Batch}` (a FilterBar's filter, `where {f}`), `{:table, Batch}` (a
  DataTable's sort, `sort {table.sort}`) and `:page` (a Pagination's page,
  `page {pager}`); a read in the fragment follows the `:as` variable that
  the calls pass.

  ## Lowering

  Solid only (`PyroManiac.Template.Ash.Solid`): each read is a
  `createRead`/`createGet` of `pyro-maniac-solid` in the component's setup,
  calling the AshTypescript RPC function of the action with the `fields`,
  `filter`, `sort` and `page` of the query. LiveView is not lowered yet.
  """

  use Pyro.Template.Extension

  alias Pyro.Template.{Component, Element, If, SlotEntry, Text}

  alias PyroManiac.Template.Ash.{
    Actions,
    Boards,
    Check,
    Collab,
    Commands,
    Grouped,
    Lists,
    Live,
    Query,
    Schema,
    Solid,
    To,
    Workflow
  }

  @impl true
  def directives do
    [
      read: [
        syntax: PyroManiac.Template.Ash.ReadSyntax,
        on: [:element, :component],
        doc:
          "Reads a list of records: `:read=\"batches <- Batch.read where ... sort ... page ...\"`."
      ],
      get: [
        syntax: PyroManiac.Template.Ash.GetSyntax,
        on: [:element, :component],
        doc: "Reads one record for the subtree: `:get=\"batch <- Batch.read where id == {id}\"`."
      ],
      to: [
        syntax: PyroManiac.Template.Ash.ToSyntax,
        on: [:element, :component],
        doc: "Links to an app component: `:to=\"BatchPage(id: {b.id})\"`."
      ],
      open: [
        syntax: PyroManiac.Template.Ash.OpenSyntax,
        on: [:element, :component],
        doc: "How `:to` opens its target: `page`, `modal` or `drawer`."
      ],
      as: [
        syntax: PyroManiac.Template.Ash.AsSyntax,
        on: [:component],
        doc:
          "Binds the component's list values (a filter, a page, a table's sort) in the whole template: `:as=\"f\"`."
      ],
      select: [
        syntax: :flag,
        on: [:component],
        doc: "The selection of a DataTable with `:as`: `table.selection`."
      ],
      presets: [
        syntax: PyroManiac.Template.Ash.PresetsSyntax,
        on: [:component],
        doc: "Saved filters of a FilterBar with `:as`: `client` (in the browser) or `server`."
      ],
      facets: [
        syntax: :flag,
        on: [:component],
        doc:
          "Counts the records of each quick search of a FilterBar with `:as`, beside it, over the read that takes its filter: `<FilterBar :as=\"f\" :facets>`."
      ],
      where: [
        syntax: PyroManiac.Template.Ash.WhereSyntax,
        on: [:slot_entry],
        doc: "The condition of a search: `:where=\"contains(batch_number, {input})\"`."
      ],
      field: [
        on: [:slot_entry, :component],
        doc:
          "A column of a field of the read's resource (`<:col :field={:batch_number} />`), or the input of a field of a form (`<TextInput :field={:notes} />`)."
      ],
      run: [
        on: [:element, :component],
        doc:
          "Runs an action on the node's event: `:run={advance(b)}`, `:run={create(Batch)}`, `:run={bulk(advance, table.selection)}`. An action with inputs opens its form."
      ],
      can: [
        on: [:element, :component],
        doc: "Renders the node only when the actor may run the action: `:can={advance(b)}`."
      ],
      confirm: [
        syntax: :value,
        text: true,
        on: [:element, :component],
        doc:
          "The question that `:run` asks first: `:confirm=\"Delete it?\"`, or an expression (nil asks nothing)."
      ],
      draft: [
        on: [:element, :component],
        doc:
          "The draft of a form (`:run`, `:form`): `{:recover}` keeps it, `{:guard}` asks before leaving."
      ],
      "form-fragment": [
        on: [:element, :component],
        doc: "The inputs of the form of `:run`: `:form-fragment={MyAppWeb.BatchFields}`."
      ],
      form: [
        syntax: PyroManiac.Template.Ash.FormSyntax,
        on: [:element, :component],
        doc:
          "A form of an action: `<form :form=\"update(b)\">`; its values are `form` in the subtree (`:form=\"f <- update(b)\"` names them)."
      ],
      inputs: [
        on: [:element, :component],
        doc:
          "Repeats the node for each row of a managed argument of the form: `:inputs={line <- :lines}`; `line[:kegs]` is a row's field, `:run={add(:lines)}` and `:run={remove(line)}` change the rows."
      ],
      steps: [
        syntax: :flag,
        on: [:component],
        doc:
          "Steps of a form (added by the form to a Steps inside it): each Step's inputs show while it is current, and Next checks them."
      ],
      edit: [
        on: [:slot_entry],
        doc: "An inline edit of a `:field` column: `:edit={update(b)}`."
      ],
      show: [
        syntax: PyroManiac.Template.Ash.ShowSyntax,
        on: [:slot_entry],
        doc: "Whether the user can hide a column: `always`, `default` or `optional`."
      ],
      url: [
        syntax: PyroManiac.Template.Ash.AsSyntax,
        on: [:component],
        doc:
          "Keeps the component's controlled value (`list_value :selected`) in the URL under a name, bound in the whole template: `<Tabs label=\"Views\" :url=\"tab\">`."
      ],
      eager: [
        syntax: :flag,
        on: [:element, :component, :slot_entry],
        doc:
          "Reads the content of a closed node (an `:if`, a tab) ahead: its reads run before it opens."
      ],
      realtime: [
        syntax: PyroManiac.Template.Ash.RealtimeSyntax,
        on: [:element, :component],
        doc:
          "How a `:read` follows the changes of its resource: `:realtime=\"create prepend, update replace, destroy remove\"`, or `reload`."
      ],
      presence: [
        on: [:component],
        doc:
          "Fills a component's `collection` with the other users on a record (`<AvatarStack :presence={batch} />`), or on the page (`<AvatarStack :presence={:page} />`)."
      ],
      navigation: [
        on: [:component],
        doc:
          "Fills a shell's `nav` slot with the items of a navigation that the actor may open: `<AppShell :navigation={MyAppWeb.Navigation}>`."
      ],
      palette: [
        on: [:component],
        doc:
          "Makes a button open and close the command palette of a navigation, as its hotkey does, and shows the button only once the palette is there: `<IconButton icon=\"command\" label=\"Command palette\" tip :palette={MyAppWeb.Navigation} />`."
      ],
      lanes: [
        on: [:component],
        doc:
          "Groups the records of the `:read` into the lanes of the resource's board, and moves them: `<KanbanBoard :read=\"b <- Batch.read\" :lanes={:stage}>`."
      ],
      reorder: [
        syntax: :flag,
        on: [:component],
        doc:
          "Moves the items of a TreeView over a tree's `:read` with the ordering's move action (`PyroManiac.Ordering` with a `parent`): a drop before, after or inside another item, also from the keyboard."
      ],
      rows: [
        on: [:component],
        doc:
          "Splits the lanes of a `:lanes` board into rows by another field (swimlanes), which a move changes too: `<KanbanBoard :read=\"t <- Task.read\" :lanes={:stage} :rows={:assignee}>`."
      ],
      range: [
        on: [:component],
        doc:
          "Limits the `:read` to the days that the component shows, by the records' date fields: `:range={{:brew_date, :package_date}}` or `:range={:due_on}`."
      ],
      group: [
        on: [:component],
        doc:
          "Groups the items of a `:range` (`<Gantt :range={...} :group={:stage}>`), or a DataTable's rows (`<DataTable :read=\"...\" :group={:stage}>`), by an enum or a boolean attribute or a `belongs_to`."
      ],
      aggregate: [
        syntax: PyroManiac.Template.Ash.AggregateSyntax,
        on: [:element, :component],
        doc:
          "A measure of a read's records, bound as a number in the whole template and filling a component's `measure` (a Metric's value): `:aggregate=\"n <- count of Batch.late\"` (`{n}`, `:if={n > 0}`), `:aggregate=\"v <- sum volume_l of Batch.this_month\"`."
      ],
      call: [
        syntax: PyroManiac.Template.Ash.CallSyntax,
        on: [:element, :component],
        doc:
          "The result of a generic action of the app, run with the actor's scope, bound in the whole template (nil until the call answers): `:call=\"stats <- Batch.stats\"` (`{stats.late}`), `:call=\"n <- Batch.stats(days: {d})\"`. The escape of the caps of grouped numbers."
      ],
      previous: [
        syntax: PyroManiac.Template.Ash.PreviousSyntax,
        on: [:component],
        doc:
          "The read of the previous period of an `:aggregate`, measured in the same call; it fills the component's `previous` (a Metric's trend): `:previous=\"Batch.last_month\"`."
      ],
      comments: [
        on: [:component],
        doc:
          "Fills a Comments with the thread of a record, and posts, edits and deletes its comments (`<Comments label=\"Comments\" :comments={batch} />`), or a Timeline with them as events (`<Timeline label=\"Comments\" :comments={batch} />`). The comment resource is found by a `has_many` of the record's resource, or named: `:comments={{batch, MyApp.Comment}}`."
      ],
      activity: [
        on: [:component],
        doc:
          "Fills a Timeline with the activity of a record, oldest first: its changes (AshPaperTrail versions: who ran which action and what changed, by the labels of the fields and of the enum values), its files (AshStorage attachments: who attached which file; the attachment resource needs `create_timestamp :inserted_at, public?: true`) and its comments: `<Timeline label=\"Activity\" :activity={batch} />`, or `:activity={{batch, MyApp.Comment}}`."
      ],
      notifications: [
        on: [:component],
        doc:
          "Fills a Notifications with the user's unread notifications, each opening the page of its subject: `<Notifications :notifications={{[batch: BatchPage], MyApp.Notification}} />`."
      ],
      workflow: [
        on: [:component],
        doc:
          "Fills a Steps with the states of a record's state machine, its state current: `<Steps label=\"Status\" :workflow={recipe} />`."
      ]
    ]
  end

  @doc "`run(...)` in an `:on-*`: runs an action on the record of the event's detail."
  @impl true
  def handlers,
    do: [
      run: [
        doc:
          "Runs an action on the record of the event's detail: `:on-move={run(schedule(detail(:id)), brew_date: detail(:start))}`."
      ]
    ]

  # Bindings ------------------------------------------------------------------------

  @doc false
  # The name of the hidden binding of a directive (the read's state for the
  # node, a get's state for its subtree), unique by its position.
  def hidden(%Directive{name: kind, line: line, column: column}),
    do: :"#{kind}_l#{line}_c#{column}"

  @doc false
  # The type of a read's state, which the name and `hidden/1` are bound to.
  def read_state(record) do
    {:map,
     [
       rows: {:list, record},
       count: {:optional, :integer},
       loading: :boolean,
       refreshing: :boolean,
       error: {:optional, :string},
       has_more: :boolean
     ]}
  end

  @doc false
  def get_state, do: {:map, [found: :boolean, loading: :boolean, error: {:optional, :string}]}

  @doc false
  # The names of the reads that are bound in the whole template: a read of a
  # resource's action whose name no other read or get takes.
  def template_wide(directives) do
    names =
      for %Directive{name: kind, value: %Query{name: n}} <- directives,
          kind in [:read, :get],
          do: n

    for %Directive{name: :read, value: %Query{source: %{type: :action}} = q} = d <- directives,
        Enum.count(names, &(&1 == q.name)) == 1,
        do: {q.name, d}
  end

  @impl true
  def prepare(pairs, env) do
    directives = Enum.map(pairs, &elem(&1, 0))

    bindings =
      for {name, %Directive{value: q}} <- template_wide(directives),
          {:ok, resource} <- [Schema.resource(q.source.module, q.source.alias)],
          into: %{},
          do: {name, read_state(Schema.record_type(resource))}

    aggregates =
      for {%Directive{name: :aggregate, value: %{name: name} = q}, _node} <- pairs,
          is_atom(name) and name != nil,
          into: %{},
          do: {name, aggregate_type(q)}

    calls =
      for {%Directive{name: :call, value: %Query{name: name} = q}, _node} <- pairs,
          type = PyroManiac.Template.Ash.Call.binding_type(q),
          into: %{},
          do: {name, type}

    with {:ok, lists} <- Lists.bindings(pairs, env) do
      {:ok,
       bindings
       |> Map.merge(aggregates)
       |> Map.merge(calls)
       |> Map.merge(lists)
       |> Map.merge(actor(env))}
    end
  end

  # The type of an aggregate's name: a count is an integer, else a float.
  defp aggregate_type(%{measure: {:count, _, _}}), do: :integer
  defp aggregate_type(%{measures: [%{kind: :count} | _]}), do: :integer
  defp aggregate_type(_aggregate), do: :float

  # The user of the session (`actor`), when the app names its resource
  # (`actor:` of `PyroManiac.App`).
  defp actor(env) do
    case Map.get(env, :app) && PyroManiac.App.actor_resource(env.app) do
      nil ->
        %{}

      user ->
        fields = PyroManiac.Types.record_fields(user) ++ [{Schema.marker(), {:enum, [user]}}]
        %{actor: {:optional, {:map, fields}}}
    end
  end

  @impl true
  def globals(:solid), do: %{actor: "pyroManiacActor"}
  def globals(_target), do: %{}

  # The texts of a Solid template are msgids of the domain `pyro_maniac`
  # (`PyroManiac.Gettext.template_text?/1`), translated in the page's locale
  # by the global of pyro-maniac-solid's provider.
  @impl true
  def text(:solid, text, _attr) do
    if PyroManiac.Gettext.template_text?(text),
      do: "pyroManiacT(#{Jason.encode!(text)})"
  end

  def text(_target, _text, _attr), do: nil

  # Checking ------------------------------------------------------------------------
  # A checked `:read`: a chart's measure, a component's collection, or a list.
  defp check_read(d, q, node, env) do
    record = q.resolved.record

    cond do
      Grouped.measure?(node, env) ->
        Grouped.check_chart(d, q, node, env)

      match?(%Component{}, node) ->
        with :ok <- Lists.check_expansion(d, node, env),
             {:ok, node, bindings} <- fill_collection(d, q, node, env, record),
             {:ok, node} <- Grouped.check_table(d, q, node, env),
             do: {:ok, node, bindings}

      true ->
        {:ok, Extension.put(node, %{d | value: q}), %{q.name => {:list, record}}}
    end
  end

  @impl true
  def check(%Directive{handler: event} = d, node, env) when is_binary(event),
    do: Boards.check_handler(d, node, env)

  def check(%Directive{name: :read, value: %Query{} = q} = d, node, env) do
    with {:ok, q} <- Check.query(q, env), do: check_read(d, q, node, env)
  end

  def check(%Directive{name: :aggregate} = d, node, env),
    do: Grouped.check_aggregate(d, node, env)

  def check(%Directive{name: :call} = d, node, env),
    do: PyroManiac.Template.Ash.Call.check(d, node, env)

  def check(%Directive{name: :previous} = d, node, env),
    do: Grouped.check_previous(d, node, env)

  def check(%Directive{name: :run, value: %Expr{quoted: {fun, _, args}}} = d, node, env)
      when fun in [:export, :import] and is_list(args),
      do: Grouped.check_transfer(d, node, env)

  def check(%Directive{name: :run, value: %Grouped.Transfer{}} = d, node, env),
    do: Grouped.check_transfer(d, node, env)

  def check(%Directive{name: :get, value: %Query{} = q} = d, node, env) do
    with {:ok, q} <- Check.query(q, env) do
      hidden = hidden(d)
      node = node |> Extension.put(%{d | value: q}) |> when_found(hidden, d)

      Commands.check({:ok, node, %{q.name => q.resolved.record, hidden => get_state()}}, d, env)
    end
  end

  # A chart's `:to` (beside its `:read`): its aggregate checks it and links
  # each point (`PyroManiac.Template.Ash.Grouped`).
  def check(%Directive{name: :to} = d, %Component{ext: ext} = node, env) do
    if Grouped.measure?(node, env) and Enum.any?(ext, &(&1.name in [:read, :grouped])),
      do: {:ok, node},
      else: check_to(d, node, env)
  end

  def check(%Directive{name: :to} = d, node, env), do: check_to(d, node, env)

  def check(%Directive{name: :facets} = d, node, env), do: Lists.check_facets(d, node, env)

  def check(%Directive{name: :as} = d, node, env), do: Lists.check_as(d, node, env)
  def check(%Directive{name: :select} = d, node, env), do: Lists.check_select(d, node, env)
  def check(%Directive{name: :presets} = d, node, env), do: Lists.check_presets(d, node, env)

  def check(%Directive{name: :url} = d, node, env),
    do: d |> Lists.check_url(node, env) |> Commands.check(d, env)

  def check(%Directive{name: :where, value: %{condition: _}}, node, _env), do: {:ok, node}

  def check(%Directive{name: :where} = d, node, env) do
    if parent?(env, :as),
      do: {:ok, node},
      else:
        {:error,
         [
           error(
             d,
             "A search's `:where` belongs to an entry of a FilterBar with `:as`: `<FilterBar :as=\"f\"><:search name=\"late\" label=\"Late\" :where=\"late? == true\" /></FilterBar>`."
           )
         ]}
  end

  def check(%Directive{name: :field} = d, %Component{} = node, env),
    do: Actions.check_input(d, node, env)

  def check(%Directive{name: :run} = d, node, env),
    do: d |> Actions.check_run(node, env) |> Commands.check(d, env)

  def check(%Directive{name: :can} = d, node, env), do: Actions.check_can(d, node, env)
  def check(%Directive{name: :confirm} = d, node, env), do: Actions.check_confirm(d, node, env)
  def check(%Directive{name: :draft} = d, node, env), do: Actions.check_draft(d, node, env)

  def check(%Directive{name: :"form-fragment"} = d, node, env),
    do: Actions.check_fragment(d, node, env)

  def check(%Directive{name: :form} = d, node, env), do: Actions.check_form(d, node, env)
  def check(%Directive{name: :edit} = d, node, env), do: Actions.check_edit(d, node, env)
  def check(%Directive{name: :inputs} = d, node, env), do: Actions.check_inputs(d, node, env)
  def check(%Directive{name: :steps} = d, node, env), do: Actions.check_steps(d, node, env)

  def check(%Directive{name: :field, value: %{field: _}}, node, _env), do: {:ok, node}

  def check(%Directive{name: :field} = d, node, env) do
    if parent?(env, :read),
      do: {:ok, Lists.failed_column(node, d, env)},
      else:
        {:error,
         [
           error(
             d,
             "A `:field` column takes its field from the `:read` of its component: `<DataTable :read=\"batches <- Batch.read\"><:col :field={:batch_number} /></DataTable>`."
           )
         ]}
  end

  def check(%Directive{name: :show, value: {:show, _}}, node, _env), do: {:ok, node}

  def check(%Directive{name: :show} = d, node, env) do
    if parent?(env, :as),
      do: {:ok, node},
      else:
        {:error,
         [
           error(
             d,
             "`:show` belongs to a column of a DataTable with `:as`, which keeps the hidden columns."
           )
         ]}
  end

  def check(%Directive{name: :open} = d, node, _env) do
    if Enum.any?(node.ext, &(&1.name in [:to, :run])),
      do: {:ok, node},
      else:
        {:error,
         [error(d, "`:open` says how `:to` or `:run` opens its target; this node has neither.")]}
  end

  def check(%Directive{name: :realtime} = d, node, env), do: Live.check_realtime(d, node, env)
  def check(%Directive{name: :presence} = d, node, env), do: Live.check_presence(d, node, env)

  def check(%Directive{name: :navigation} = d, node, env),
    do: Live.check_navigation(d, node, env)

  def check(%Directive{name: :palette} = d, node, env), do: Live.check_palette(d, node, env)

  def check(%Directive{name: :comments} = d, node, env), do: Collab.check_comments(d, node, env)
  def check(%Directive{name: :activity} = d, node, env), do: Collab.check_activity(d, node, env)

  def check(%Directive{name: :notifications} = d, node, env),
    do: Collab.check_notifications(d, node, env)

  def check(%Directive{name: :lanes} = d, node, env), do: Boards.check_lanes(d, node, env)
  def check(%Directive{name: :workflow} = d, node, env), do: Workflow.check(d, node, env)
  def check(%Directive{name: :rows} = d, node, env), do: Boards.check_rows(d, node, env)
  def check(%Directive{name: :reorder, value: %{rpc: _}}, node, _env), do: {:ok, node}
  def check(%Directive{name: :reorder} = d, node, env), do: Boards.check_reorder(d, node, env)

  def check(%Directive{name: :group} = d, node, env) do
    if Grouped.table_group?(node, env),
      do: Grouped.check_group(d, node, env),
      else: Boards.check_group(d, node, env)
  end

  def check(%Directive{name: :range} = d, node, env), do: Boards.check_range(d, node, env)

  def check(_directive, node, _env), do: {:ok, node}

  # A route of the server (`:to="/sign-out"`): a full load of the path.
  defp check_to(%Directive{value: %To{server: path}} = d, node, env) when is_binary(path) do
    if Enum.any?(node.ext, &(&1.name == :open)) do
      {:error, [error(d, "`:open` opens a page of the app; `#{path}` is a route of the server.")]}
    else
      with {:ok, node} <- fill_href(d, node, env), do: {:ok, Extension.put(node, d)}
    end
  end

  defp check_to(%Directive{value: %To{} = to} = d, node, env) do
    with {:ok, to} <- Check.to(to, env),
         {:ok, node} <- fill_href(d, node, env) do
      Commands.check({:ok, Extension.put(node, %{d | value: to})}, d, env)
    end
  end

  # The component of a slot entry has the directive `name` (whose check then
  # reported its error).
  defp parent?(env, name) do
    case env[:parent] do
      %Component{ext: ext} -> Enum.any?(ext, &(&1.name == name))
      _ -> false
    end
  end

  defp error(%{line: line, column: column}, message),
    do: %{line: line, column: column, message: message}

  # A read on a component fills its `collection` with the read's rows, and
  # its `:field` columns name fields of the read's resource.
  defp fill_collection(d, q, %Component{} = node, env, record) do
    with {:ok, node} <- Lists.check_fields(node, q.resolved.resource, q.resolved.action, env) do
      fill_rows(d, q, node, env, record)
    end
  end

  defp fill_rows(d, q, %Component{} = node, env, record) do
    ir = env[:component] && env.component.(node.module)
    name = inspect(node.module) |> String.split(".") |> List.last()

    case ir && ir.collections do
      [collection | _] ->
        prop = Atom.to_string(collection.name)

        if Enum.any?(node.attrs, &(&1.name == prop)) do
          {:error, [error(d, "`:read` fills `#{prop}` of #{name}; remove `#{prop}=...`.")]}
        else
          hidden = hidden(d)

          {key, state} = state_field(node, record, env)
          node = with_tree(node, record, env, d)

          {:ok,
           Extension.put(%{node | attrs: node.attrs ++ [field_attr(prop, hidden, key, d)]}, %{
             d
             | value: q
           }), %{hidden => state}}
        end

      # A component without a collection (a Section): the name is the list of
      # records for its children and slot entries, as on an element.
      _ ->
        {:ok, Extension.put(node, %{d | value: q}), %{q.name => {:list, record}}}
    end
  end

  # A read of a tree on a TreeView: the tree's directive, which the read's
  # lowering takes.
  defp with_tree(node, record, env, d) do
    case Boards.tree(node, record, env) do
      nil ->
        node

      tree ->
        directive = %Directive{
          name: :tree,
          extension: __MODULE__,
          value: tree,
          line: d.line,
          column: d.column
        }

        %{node | ext: node.ext ++ [directive]}
    end
  end

  # A board fills its lanes, a time axis its items, else the rows.
  defp state_field(node, record, env) do
    case Boards.state_field(node, record, env) do
      {key, type} ->
        {:map, fields} = read_state(record)
        {key, {:map, fields ++ [{key, type}]}}

      nil ->
        {:rows, read_state(record)}
    end
  end

  @doc false
  # Whether a read on a component fills its collection (else it binds its
  # name for the subtree).
  def fills_collection?(%Component{attrs: attrs}, %Directive{} = d),
    do: Enum.any?(attrs, &(&1.line == d.line and &1.column == d.column))

  def fills_collection?(_node, _d), do: false

  # `prop={hidden.key}`, at the directive's place.
  defp field_attr(prop, hidden, key, d) do
    meta = [line: d.line, column: d.column]
    quoted = {{:., meta, [{hidden, meta, nil}, key]}, [no_parens: true] ++ meta, []}

    %Attr{
      name: prop,
      value: %Expr{quoted: quoted, source: "#{hidden}.#{key}", line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }
  end

  # A get's subtree renders once its record is found.
  defp when_found(node, hidden, d) do
    meta = [line: d.line, column: d.column]
    quoted = {{:., meta, [{hidden, meta, nil}, :found]}, [no_parens: true] ++ meta, []}
    condition = %Expr{quoted: quoted, source: "#{hidden}.found", line: d.line, column: d.column}

    wrap = fn children -> Enum.map(children, &when_found_child(&1, condition)) end

    case node do
      %Component{} = c ->
        %{
          c
          | children: wrap.(c.children),
            slots:
              Enum.map(c.slots, fn %SlotEntry{} = s -> %{s | children: wrap.(s.children)} end)
        }

      %Element{} = e ->
        %{e | children: wrap.(e.children)}
    end
  end

  defp when_found_child(%Text{text: text} = t, condition) do
    if String.trim(text) == "", do: t, else: %If{condition: condition, then: t}
  end

  defp when_found_child(child, condition), do: %If{condition: condition, then: child}

  # `:to` fills what the node declares for navigation: an `<a>`'s `href`, or
  # a component's `navigation prop: ...` (Link, LinkButton, NavItem,
  # MenuItem: `href`).
  # A component's `navigation event: ...` (Button's `click`): the lowering
  # adds the event's handler.
  defp fill_href(d, node, env) do
    case navigation_prop(node, env) do
      # Solid lowers it to a handler of the event (`pyroManiacGo`).
      {:event, _event} ->
        {:ok, node}

      {:ok, prop} ->
        if Enum.any?(node.attrs, &(&1.name == prop)) do
          {:error, [error(d, "`:to` fills `#{prop}`; remove `#{prop}=...`.")]}
        else
          # A string types the attribute; Solid lowers it to the link's URL
          # with its values.
          attr = %Attr{
            name: prop,
            value: %Expr{quoted: "", source: ~s(""), line: d.line, column: d.column},
            line: d.line,
            column: d.column
          }

          {:ok, %{node | attrs: node.attrs ++ [attr]}}
        end

      {:error, message} ->
        {:error, [error(d, message)]}
    end
  end

  defp navigation_prop(%Element{tag: "a"}, _env), do: {:ok, "href"}

  defp navigation_prop(%Element{tag: tag}, _env),
    do:
      {:error,
       "`<#{tag}>` does not navigate, so `:to` has nothing to fill. Put `:to` on an `<a>`, or on a component that declares `navigation` (a Link)."}

  defp navigation_prop(%Component{module: module}, env) do
    name = inspect(module) |> String.split(".") |> List.last()

    case env[:component] && env.component.(module) do
      %{navigation: %{prop: prop}} when not is_nil(prop) ->
        {:ok, Atom.to_string(prop)}

      %{navigation: %{event: event}} when not is_nil(event) ->
        {:event, event}

      _ ->
        {:error,
         "#{name} declares no `navigation`, which `:to` fills. Use a component that declares it (a Link, a LinkButton), or an `<a>`."}
    end
  end

  # Prop types ----------------------------------------------------------------------

  @doc "A resource as a prop type: its record (`PyroManiac.Template.Ash.Schema.record_type/1`)."
  @impl true
  # A Pagination's page, as a fragment's arg: `args: [pager: :page]`; a read
  # in the fragment takes it in `page {pager}`.
  def prop_type(:page), do: Lists.page_type()

  def prop_type(module) when is_atom(module) and module not in [nil, true, false] do
    if Schema.resource?(module), do: Schema.record_type(module)
  end

  # A form fragment's values (`form_fragment`).
  def prop_type({:form, resource, actions}) when is_atom(resource) do
    with_resource(resource, &Actions.form_type(&1, actions))
  end

  # A read's state, as a fragment's arg: `args: [batches: {:read, Batch}]`.
  def prop_type({:read, resource}),
    do: with_resource(resource, &read_state(Schema.record_type(&1)))

  # A FilterBar's filter of a resource, as a fragment's arg: `args: [f:
  # {:filter, Batch}]`; a read in the fragment takes it in `where {f}`.
  def prop_type({:filter, resource}), do: with_resource(resource, &Lists.filter_arg_type/1)

  # A DataTable's sort and columns over a read of a resource, as a
  # fragment's arg: `args: [table: {:table, Batch}]`; a read in the
  # fragment takes it in `sort {table.sort}`.
  def prop_type({:table, resource}), do: with_resource(resource, &Lists.table_arg_type/1)

  def prop_type(_type), do: nil

  defp with_resource(resource, fun) do
    if is_atom(resource) and Schema.resource?(resource),
      do: fun.(resource),
      else: {:error, "#{inspect(resource)} is not an Ash resource."}
  end

  # `form.actual_og` under `:if={action_of(form) == :update}`.
  @impl true
  def field_type(subject, key, facts), do: Actions.field_type(subject, key, facts)

  @impl true
  def prop_types,
    do: [
      {"Resource", "a record of an Ash resource"},
      {"{:read, Resource}",
       "the state of a read: `rows`, `count`, `loading`, `refreshing`, `error`, `has_more`"},
      {"{:filter, Resource}", "a FilterBar's filter, which a read takes in `where {f}`"},
      {"{:table, Resource}",
       "a DataTable's `sort` and `columns`, which a read takes in `sort {table.sort}`"},
      {":page", "a Pagination's page, which a read takes in `page {pager}`"},
      {"{:form, Resource, [actions]}", "the values of a form (`form_fragment`)"}
    ]

  # Functions -----------------------------------------------------------------------

  @doc "`text(value)` and `label(:field)` (`PyroManiac.Template.Ash.Functions`)."
  @impl true
  def functions, do: PyroManiac.Template.Ash.Functions.functions()

  # Lowering ------------------------------------------------------------------------

  @impl true
  def bound(:solid, %Directive{name: kind} = d) when kind in [:read, :as, :url],
    do: Solid.bound(d)

  def bound(:solid, %Directive{name: :aggregate} = d),
    do: PyroManiac.Template.Ash.SolidGrouped.bound(d)

  def bound(:solid, %Directive{name: :call} = d),
    do: PyroManiac.Template.Ash.SolidCall.bound(d)

  def bound(_target, _directive), do: %{}

  @impl true
  def lower(:solid, %Directive{name: name} = d, node, ctx) when name in [:inputs, :steps],
    do: PyroManiac.Template.Ash.SolidActions.lower(d, node, ctx)

  # The first directive of the template writes the setup of the list values
  # (`SolidLists.with_values/3`), whichever it is: a `:presence={:page}` in
  # the page's header comes before the `:as` and the `:url` of the page.
  def lower(:solid, %Directive{name: name} = d, node, ctx)
      when name in [:realtime, :presence, :navigation, :palette] do
    d
    |> PyroManiac.Template.Ash.SolidLive.lower(node, ctx)
    |> PyroManiac.Template.Ash.SolidLists.with_values(d, ctx)
  end

  def lower(:solid, %Directive{handler: event} = d, node, ctx) when is_binary(event) do
    d
    |> PyroManiac.Template.Ash.SolidBoards.lower(node, ctx)
    |> PyroManiac.Template.Ash.SolidLists.with_values(d, ctx)
  end

  def lower(:solid, %Directive{name: name} = d, node, ctx)
      when name in [:aggregate, :grouped, :previous],
      do: PyroManiac.Template.Ash.SolidGrouped.lower(d, node, ctx)

  def lower(:solid, %Directive{name: :run, value: %Grouped.Transfer{}} = d, node, ctx),
    do: PyroManiac.Template.Ash.SolidGrouped.lower(d, node, ctx)

  def lower(:solid, %Directive{name: :facets} = d, node, ctx) do
    ctx = Map.put(ctx, :lists, PyroManiac.Template.Ash.SolidLists.info(ctx))

    d
    |> PyroManiac.Template.Ash.SolidLists.lower_facets(node, ctx)
    |> PyroManiac.Template.Ash.SolidLists.with_values(d, ctx)
  end

  def lower(:solid, %Directive{name: :call} = d, node, ctx),
    do: PyroManiac.Template.Ash.SolidCall.lower(d, node, ctx)

  def lower(:solid, %Directive{name: name} = d, node, ctx)
      when name in [:lanes, :rows, :range, :group, :tree, :reorder],
      do: PyroManiac.Template.Ash.SolidBoards.lower(d, node, ctx)

  def lower(:solid, %Directive{name: name} = d, node, ctx)
      when name in [:comments, :activity, :notifications],
      do: PyroManiac.Template.Ash.SolidCollab.lower(d, node, ctx)

  # `:workflow` wrote its steps at the check.
  def lower(_target, %Directive{name: :workflow}, node, _ctx), do: %{node: node}

  def lower(:solid, %Directive{} = d, node, ctx), do: Solid.lower(d, node, ctx)
  def lower(_target, _directive, _node, _ctx), do: :unsupported
end
