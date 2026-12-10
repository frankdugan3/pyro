defmodule PyroManiac.Template.Ash do
  @moduledoc """
  Ash in `~PYRO` templates: the template extension
  (`Pyro.Template.Extension`) of pyro_maniac, with the prefix `pm`. Its
  directives read records through the resources' actions, run actions,
  make forms and link to app components. Pyro knows nothing of Ash; this
  extension parses, types and lowers its directives.

      use Pyro.Component, design: "...", template_extensions: [PyroManiac.Template.Ash]

  Each directive is a module of `PyroManiac.Directives` (the behaviour:
  `PyroManiac.Directive`), whose moduledoc says what it does, its value,
  where it goes, its companions, an example, its errors and its runtime;
  `documentation/directives.cheatmd` lists them all. This module lists
  them (`directive_modules/0`) and dispatches each occurrence to its
  module's `check`, `lower` and `bound`.

  ## Names

  The template writes a directive with the prefix and a dash
  (`:pm-read`), and the handler and the functions with the prefix and an
  underscore: `pm_run(...)` in an `:on-*`
  (`PyroManiac.Directives.RunHandler`), `pm_text(value)`,
  `pm_label(:field)` and `pm_action_of(form)`
  (`PyroManiac.Template.Ash.Functions`). An old name (`:read`, `:as`,
  `text(...)`) is a compile error that names the new one (`renamed/0`).

  The resources and the targets are aliases of the template's module
  (`alias MyApp.Production.Batch`), or modules.

  ## Built-in commands

  A layer's record navigation (K, J), a form's Save (Mod+S) and a
  `:pm-bind` view switcher (V, Shift+V) are commands of the runtime; an
  app `:shortcut` with their keys on a page that has them is an error
  (`PyroManiac.Template.Ash.Commands`).

  ## Prop types

  A prop may be typed by a resource (`prop :batch, MyApp.Batch`): a
  record, with the resource's public fields and relationships
  (`prop_type/1`). A read that passes its records to the component loads
  what the component reads of them (`Pyro.Component.Info.reads/2`).

  A fragment takes the bindings of the directives in its `args` by short
  forms (`prop_types/0`): `{:read, Batch}` (a read's state), `{:filter,
  Batch}` (a FilterBar's filter, `where {f}`), `{:table, Batch}` (a
  DataTable's sort, `sort {table.sort}`) and `:page` (a Pagination's page,
  `page {pager}`); a read in the fragment follows the `:pm-bind` variable
  that the calls pass.

  ## Lowering

  Solid (`PyroManiac.Template.Ash.Solid` and its areas): each read is a
  `createRead`/`createGet` of `pyro-maniac-solid` in the component's setup,
  calling the AshTypescript RPC function of the action with the `fields`,
  `filter`, `sort` and `page` of the query. LiveView lowers only
  `:pm-workflow` yet; any other directive is a compile error there.
  """

  use Pyro.Template.Extension

  alias Pyro.Template.Component
  alias PyroManiac.Template.Ash.{Actions, Lists, Query, Schema, SolidLists}
  alias PyroManiac.Template.Ash.Actions.Call
  alias PyroManiac.Directives, as: D

  @modules [
    D.Read,
    D.Get,
    D.Options,
    D.Bind,
    D.Selectable,
    D.SavedFilters,
    D.SearchCounts,
    D.Where,
    D.Column,
    D.Visibility,
    D.Group,
    D.Realtime,
    D.Preload,
    D.Run,
    D.IfCan,
    D.Confirm,
    D.Draft,
    D.EditIdle,
    D.RunForm,
    D.Form,
    D.Field,
    D.EachInput,
    D.Input,
    D.InlineEdit,
    D.Steps,
    D.To,
    D.OpenIn,
    D.Navigation,
    D.PaletteToggle,
    D.Workflow,
    D.Lanes,
    D.Swimlanes,
    D.Reorder,
    D.VisibleRange,
    D.Tree,
    D.Aggregate,
    D.CompareTo,
    D.Call,
    D.Grouped,
    D.Presence,
    D.Comments,
    D.Activity,
    D.Notifications
  ]

  @doc "The modules of the directives (`PyroManiac.Directive`), in the cheatsheet's order."
  def directive_modules, do: @modules

  @doc "The module of a directive by its bare name (`:read`), or nil."
  def directive_module(name) do
    Enum.find(@modules, &(&1.spec()[:name] == name))
  end

  @impl true
  def prefix, do: "pm"

  @impl true
  def directives do
    for module <- @modules,
        module.spec()[:listed],
        do: PyroManiac.Directive.extension_spec(module)
  end

  @impl true
  def handlers, do: [run: Keyword.take(D.RunHandler.spec(), [:doc]) ++ [see: D.RunHandler]]

  @renamed [
    {":read", "`:read` is now `:pm-read`; on an input, `:pm-options`."},
    {":get", "`:get` is now `:pm-get`."},
    {":to", "`:to` is now `:pm-to`."},
    {":open", "`:open` is now `:pm-open-in`."},
    {":as", "`:as` is now `:pm-bind`."},
    {":url", "`:url` is now `:pm-bind`."},
    {":select", "`:select` is now `:pm-selectable`."},
    {":presets",
     "`:presets` is now `:pm-saved-filters`: `:pm-saved-filters=\"client\"` or `:pm-saved-filters={{:server, MyApp.FilterPreset}}`."},
    {":facets", "`:facets` is now `:pm-search-counts`."},
    {":where", "`:where` is now `:pm-where`."},
    {":field", "`:field` is now `:pm-column` on a column, and `:pm-field` on an input."},
    {":run", "`:run` is now `:pm-run`."},
    {":can", "`:can` is now `:pm-if-can`."},
    {":confirm", "`:confirm` is now `:pm-confirm`."},
    {":draft", "`:draft={:recover}` is now `:pm-draft=\"recover\"` (`guard`, `discard`)."},
    {":form-fragment", "`:form-fragment` is now `:pm-run-form`."},
    {":form",
     "`:form=\"update(b)\"` is now `:pm-form={update(b)}` (`{f <- update(b)}` names it)."},
    {":inputs", "`:inputs` is now `:pm-each-input`."},
    {":edit", "`:edit` is now `:pm-inline-edit`."},
    {":show", "`:show` is now `:pm-visibility`."},
    {":eager", "`:eager` is now `:pm-preload`."},
    {":realtime", "`:realtime` is now `:pm-realtime`."},
    {":presence", "`:presence` is now `:pm-presence`."},
    {":navigation", "`:navigation` is now `:pm-navigation`."},
    {":palette", "`:palette` is now `:pm-palette-toggle`."},
    {":lanes", "`:lanes` is now `:pm-lanes`."},
    {":rows", "`:rows` is now `:pm-swimlanes`."},
    {":range", "`:range` is now `:pm-visible-range`."},
    {":reorder", "`:reorder` is now `:pm-reorder`."},
    {":group", "`:group` is now `:pm-group`."},
    {":aggregate", "`:aggregate` is now `:pm-aggregate`."},
    {":previous", "`:previous=\"Batch.last_month\"` is now `:pm-compare-to={Batch.last_month}`."},
    {":call", "`:call` is now `:pm-call`."},
    {":comments", "`:comments` is now `:pm-comments`."},
    {":activity", "`:activity` is now `:pm-activity`."},
    {":notifications", "`:notifications` is now `:pm-notifications`."},
    {":workflow", "`:workflow` is now `:pm-workflow`."},
    {"run", "`run(...)` is now `pm_run(...)`."},
    {"text", "`text(...)` is now `pm_text(...)`."},
    {"label", "`label(...)` is now `pm_label(...)`."},
    {"action_of", "`action_of(...)` is now `pm_action_of(...)`."}
  ]

  @impl true
  def renamed, do: @renamed

  # Dispatch ------------------------------------------------------------------------

  defp module_of(%Directive{handler: event}) when is_binary(event), do: D.RunHandler
  defp module_of(%Directive{name: name}), do: directive_module(name)

  @impl true
  def check(%Directive{} = d, node, env) do
    case module_of(d) do
      nil -> {:ok, node}
      module -> module.check(d, node, env)
    end
  end

  # The first directive of the template writes the setup of the list values
  # (`SolidLists.with_values/3`), whichever it is: a `:pm-presence={:page}`
  # in the page's header comes before the `:pm-bind`s of the page.
  @impl true
  def lower(target, %Directive{} = d, node, ctx) do
    case module_of(d) do
      nil ->
        :unsupported

      module when target == :solid ->
        ctx = Map.put_new_lazy(ctx, :lists, fn -> SolidLists.info(ctx) end)

        case module.lower(:solid, d, node, ctx) do
          :unsupported -> :unsupported
          result -> SolidLists.with_values(result, d, ctx)
        end

      module ->
        module.lower(target, d, node, ctx)
    end
  end

  # An action call keeps its typed record and inputs in its `%Call{}`; a
  # read loads the fields that they read (`create(Test, batch_id: b.id)`).
  @impl true
  def holes(%Directive{value: value}), do: call_holes(value)

  defp call_holes(%Call{} = c), do: List.wrap(c.record) ++ Enum.map(c.input, &elem(&1, 1))
  defp call_holes(%{call: %Call{} = c} = v), do: call_holes(c) ++ call_holes(Map.delete(v, :call))
  defp call_holes(value), do: Extension.exprs(value)

  @impl true
  def bound(target, %Directive{} = d) do
    case module_of(d) do
      nil -> %{}
      module -> module.bound(target, d)
    end
  end

  # Bindings ------------------------------------------------------------------------

  @doc false
  # The name of the hidden binding of a directive (the read's state for the
  # node, a get's state for its subtree), unique by its position.
  def hidden(%Directive{name: kind, line: line, column: column}),
    do: :"#{String.replace(Atom.to_string(kind), "-", "_")}_l#{line}_c#{column}"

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
        fields = PyroManiac.App.actor_fields(user) ++ [{Schema.marker(), {:enum, [user]}}]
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

  @doc false
  # Whether a read on a component fills its collection (else it binds its
  # name for the subtree).
  def fills_collection?(%Component{attrs: attrs}, %Directive{} = d),
    do: Enum.any?(attrs, &(&1.line == d.line and &1.column == d.column))

  def fills_collection?(_node, _d), do: false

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

  @doc "`pm_text(value)`, `pm_label(:field)` and `pm_action_of(form)` (`PyroManiac.Template.Ash.Functions`)."
  @impl true
  def functions, do: PyroManiac.Template.Ash.Functions.functions()
end
