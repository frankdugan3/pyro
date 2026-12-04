defmodule PyroManiac.Template.Ash.Collab do
  @moduledoc """
  The checks of `:comments`, `:activity` and `:notifications`
  (`PyroManiac.Template.Ash`): the comments on a record and the user's
  notifications. A directive validates the resource that it names (written
  whole, `MyApp.Production.Comment`): it has the extension, and a
  relationship to the record (to each subject).

  `:comments={batch}` finds the comment resource by a `has_many` of the
  record's resource to a resource with `PyroManiac.Comments`;
  `:comments={{batch, MyApp.Comment}}` names it.

    * On a component with a `post` event (Comments),
      `<Comments label="Comments" :comments={batch} />` fills the
      component's `collection` with the thread of the record (the `thread`
      action of the comment resource; each body as sanitized HTML,
      `body_html`), its `people` with the users that match the `@` query
      that the component's `search` sends (the `people` action of the
      comment resource: its label contains the query, ignoring case, 10 at
      a time), and its `busy`; the component's `post`, `edit` and `delete` run the
      comment actions.
    * On another component (Timeline), `<Timeline label="Comments"
      :comments={batch} />` fills its `collection` with the comments as
      events (`id`, `date`, `label`), oldest first, and its `busy`.
    * `<Timeline label="Activity" :activity={batch} />` fills its
      `collection` with the record's activity, oldest first: its changes
      (the AshPaperTrail versions of its resource: who ran which action,
      and what changed, by the labels of the fields and of the enum
      values) and its comments (when its resource has a comment resource,
      or `:activity={{batch, MyApp.Comment}}` names it). The version
      resource is exposed (`expose :read`, through `version_extensions`
      and a mixin) and its read loads the actor.
    * `<Notifications :notifications={{[batch: BatchPage], MyApp.Notification}} />`
      fills the component's `collection` with the user's unread
      notifications (the `unread` action, `PyroManiac.Notifications`); a
      notification about a record opens the page that the keyword names
      for its subject (the page's route takes the record's id), and `read`
      and `read_all` mark them as read.
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, Extension, Types}
  alias PyroManiac.Template.Ash.Schema

  @comment {:map,
            [
              id: :string,
              author_name: :string,
              author_id: {:optional, :string},
              body: {:optional, :string},
              inserted_at: :string,
              edited: {:optional, :boolean},
              deleted: {:optional, :boolean},
              mine: {:optional, :boolean},
              reply_to: {:optional, :string}
            ]}

  @person {:map, [id: :string, name: :string]}
  @event {:map, [id: :string, date: :string, label: :string]}
  @notification {:map, [id: :string, text: :string, at: :string]}

  @doc "The type of the state of `:comments`."
  def comments_state,
    do: {:map, [items: {:list, @comment}, people: {:list, @person}, busy: :boolean]}

  @doc "The type of the state of `:comments` on a component without a composer (Timeline)."
  def events_state, do: {:map, [items: {:list, @event}, busy: :boolean]}

  @doc "The type of the state of `:notifications`."
  def notifications_state, do: {:map, [items: {:list, @notification}, busy: :boolean]}

  @doc "Checks `:comments={record}` (or `{{record, CommentResource}}`)."
  def check_comments(%Directive{value: %Expr{} = e} = d, %Component{} = node, env) do
    {record, named} =
      case e.quoted do
        {record, named} -> {record, named}
        record -> {record, nil}
      end

    with {:ok, te, resource} <- record(d, %{e | quoted: record}, env),
         {:ok, comments} <- comment_resource(d, named, resource),
         {:ok, prop} <- collection(d, node, env) do
      events = events(node, env)

      if "post" in events,
        do: fill_thread(d, node, env, te, comments, resource, prop, events),
        else: fill_events(d, node, env, te, comments, resource, prop)
    end
  end

  def check_comments(d, _node, _env),
    do:
      error(
        d,
        "`:comments` takes a record, on a component: `<Comments :comments={batch} />`, or `:comments={{batch, MyApp.Production.Comment}}`."
      )

  defp fill_thread(d, node, env, te, comments, resource, prop, events) do
    with {:ok, info} <- comments_info(d, comments, resource) do
      info = Map.put(info, :events, events)

      fill(d, node, env, %{te | typed: {:comments, info, te.typed}}, comments_state(), [
        {prop, :items},
        {"people", :people},
        {"busy", :busy}
      ])
    end
  end

  defp fill_events(d, node, env, te, comments, resource, prop) do
    with {:ok, info} <- comment_events_info(d, comments, resource) do
      fill(d, node, env, %{te | typed: {:comment_events, info, te.typed}}, events_state(), [
        {prop, :items},
        {"busy", :busy}
      ])
    end
  end

  @doc """
  Checks `:activity={record}` (or `{{record, CommentResource}}`): the
  record's AshPaperTrail versions and its comments, as the events of a
  component's `collection` (a Timeline).
  """
  def check_activity(%Directive{value: %Expr{} = e} = d, %Component{} = node, env) do
    {record, named} =
      case e.quoted do
        {record, named} -> {record, named}
        record -> {record, nil}
      end

    with {:ok, te, resource} <- record(d, %{e | quoted: record}, env),
         {:ok, versions} <- versions_info(d, resource),
         {:ok, comments} <- activity_comments(d, named, resource, versions),
         {:ok, prop} <- collection(d, node, env) do
      info = %{resource: inspect(resource), versions: versions, comments: comments}

      fill(d, node, env, %{te | typed: {:activity, info, te.typed}}, events_state(), [
        {prop, :items},
        {"busy", :busy}
      ])
    end
  end

  def check_activity(d, _node, _env),
    do:
      error(
        d,
        "`:activity` takes a record, on a component: `<Timeline :activity={batch} />`, or `:activity={{batch, MyApp.Production.Comment}}`."
      )

  # The comments of an activity: the named comment resource, else the one of
  # a `has_many`, else none (when the record has versions).
  defp activity_comments(d, nil, resource, versions) do
    case comment_resource(d, nil, resource) do
      {:ok, comments} ->
        comment_events_info(d, comments, resource)

      {:error, _} when versions != nil ->
        {:ok, nil}

      {:error, _} ->
        error(
          d,
          "#{Schema.short(resource)} has neither versions (AshPaperTrail) nor comments (a `has_many` to a resource with `PyroManiac.Comments`), which `:activity` shows."
        )
    end
  end

  defp activity_comments(d, named, resource, _versions) do
    with {:ok, comments} <- comment_resource(d, named, resource) do
      comment_events_info(d, comments, resource)
    end
  end

  defp comment_events_info(d, comments, resource) do
    with {:ok, rpc} <- rpcs(d, comments, thread: :thread) do
      rel = PyroManiac.Comments.relationship_to(comments, resource)
      {:ok, %{resource: inspect(comments), parent: parent_field(comments, rel), rpc: rpc.thread}}
    end
  end

  # The versions of a resource with AshPaperTrail (read through its own
  # options, so pyro_maniac does not depend on it): the version resource's
  # exposed read, the actor that a version belongs to, how the changes are
  # kept, and the labels of the fields and of the actions.
  defp versions_info(d, resource) do
    if AshPaperTrail.Resource in Spark.extensions(resource) do
      version =
        paper_trail(resource, :version_resource, nil) || Module.concat([resource, Version])

      case Schema.resource?(version) && Schema.rpc_function(version, :read) do
        rpc when is_binary(rpc) ->
          {:ok,
           %{
             resource: inspect(version),
             rpc: rpc,
             source: Schema.client(version, :version_source_id),
             named: paper_trail(resource, :store_action_name?, false),
             mode: Atom.to_string(paper_trail(resource, :change_tracking_mode, :snapshot)),
             actor: version_actor(resource, version),
             fields: version_fields(resource),
             actions: version_actions(resource)
           }}

        _ ->
          error(
            d,
            "The versions of #{Schema.short(resource)} (#{Schema.short(version)}) have no RPC read: add `version_extensions extensions: [PyroManiac.Resource, AshTypescript.Resource]` to its `paper_trail` and `expose :read` in the version's mixin, with `PyroManiac.Domain.Typescript` on its domain."
          )
      end
    else
      {:ok, nil}
    end
  end

  defp paper_trail(resource, option, default),
    do: Spark.Dsl.Extension.get_opt(resource, [:paper_trail], option, default)

  # The relationship of a version to its actor (`belongs_to_actor`) when the
  # version's read loads it, and the field that names the actor.
  defp version_actor(resource, version) do
    exposed = Schema.exposed(version, :read)

    resource
    |> Spark.Dsl.Extension.get_entities([:paper_trail])
    |> Enum.find_value(fn
      %{__struct__: AshPaperTrail.Resource.BelongsToActor, name: name} ->
        with %{destination: dest} <- Ash.Resource.Info.public_relationship(version, name),
             true <- exposed != nil and Schema.in_list?(exposed.loads, [name]),
             label when label != nil <- actor_label(dest) do
          %{field: Schema.client(version, name), label: Schema.client(dest, label)}
        else
          _ -> nil
        end

      _ ->
        nil
    end)
  end

  defp actor_label(dest) do
    Schema.label_field(dest) ||
      Enum.find([:name, :label, :title, :email], &Ash.Resource.Info.public_attribute(dest, &1))
  end

  # The public, tracked attributes of the resource by their name in the
  # changes: the label, and the kind and labels of the value (`text/1`); a
  # `belongs_to` key is named by its relationship, without its value.
  defp version_fields(resource) do
    ignored = paper_trail(resource, :ignore_attributes, [])

    keys =
      for %{type: :belongs_to, source_attribute: key, name: name} <-
            Ash.Resource.Info.relationships(resource),
          into: %{},
          do: {key, name}

    for attribute <- Ash.Resource.Info.public_attributes(resource),
        attribute.name not in ignored,
        not attribute.primary_key?,
        not attribute.sensitive?,
        into: %{} do
      case Map.fetch(keys, attribute.name) do
        {:ok, name} ->
          {attribute.name, %{label: PyroManiac.Info.field_label(name), kind: "ref", labels: []}}

        :error ->
          {kind, labels} =
            PyroManiac.Template.Ash.Functions.resource_field_kind(resource, attribute.name)

          {attribute.name,
           %{label: PyroManiac.Info.field_label(attribute.name), kind: kind, labels: labels}}
      end
    end
  end

  @doc false
  # The labels of the actions that make versions (`PyroManiac.Gettext` lists
  # them as messages).
  def version_actions(resource) do
    for action <- Ash.Resource.Info.actions(resource),
        action.type in [:create, :update, :destroy],
        into: %{},
        do: {action.name, PyroManiac.Info.field_label(action.name)}
  end

  @doc "Checks `:notifications={{[subject: Page], NotificationResource}}`."
  def check_notifications(
        %Directive{value: %Expr{quoted: {quoted, named}} = e} = d,
        %Component{} = node,
        env
      )
      when is_list(quoted) do
    with {:ok, pages} <- pages(d, quoted),
         {:ok, notifications} <- named_resource(d, named, PyroManiac.Notifications),
         {:ok, info} <- notifications_info(d, notifications, pages),
         {:ok, prop} <- collection(d, node, env) do
      info = Map.put(info, :events, events(node, env))

      fill(d, node, env, %{e | typed: {:notifications, info}}, notifications_state(), [
        {prop, :items},
        {"busy", :busy}
      ])
    end
  end

  def check_notifications(d, _node, _env),
    do:
      error(
        d,
        "`:notifications` takes the pages of the subjects and the notification resource, on a component: `<Notifications :notifications={{[batch: BatchPage], MyApp.Production.Notification}} />`."
      )

  # The record ------------------------------------------------------------------------

  defp record(d, e, env) do
    with {:ok, te} <- type(e, env) do
      case Schema.resource_of(Types.type_of(te.typed)) do
        nil ->
          error(
            d,
            "`:#{d.name}` takes a record of a resource: the record of a `:get` (`:#{d.name}={batch}`)."
          )

        resource ->
          {:ok, te, resource}
      end
    end
  end

  defp type(e, env) do
    case Types.type_expr(e, env) do
      {:ok, te} -> {:ok, te}
      {:error, error} -> {:error, [error]}
    end
  end

  # The resource that a directive names, with its extension.
  defp named_resource(d, quoted, extension) do
    module = page_module(quoted)
    what = if extension == PyroManiac.Comments, do: "comment", else: "notification"

    cond do
      module == nil ->
        error(
          d,
          "`:#{d.name}` names the #{what} resource second, written whole: `MyApp.Production.#{String.capitalize(what)}`."
        )

      not Schema.resource?(module) ->
        error(d, "`#{inspect(module)}` is not an Ash resource. Write the module whole.")

      extension not in Spark.extensions(module) ->
        error(
          d,
          "#{Schema.short(module)} is not a #{what} resource: add `#{inspect(extension)}` to its extensions."
        )

      true ->
        {:ok, module}
    end
  end

  # The info of the lowering --------------------------------------------------------

  defp comments_info(d, comments, resource) do
    rel = PyroManiac.Comments.relationship_to(comments, resource)

    with {:ok, rpcs} <-
           rpcs(d, comments,
             thread: :thread,
             create: :create,
             edit: :edit,
             delete: :delete,
             people: :people
           ) do
      {:ok, %{resource: inspect(comments), parent: parent_field(comments, rel), rpc: rpcs}}
    end
  end

  # The comment resource of `:comments`: the one that it names, else the one
  # that a `has_many` of the record's resource leads to; it has comments on
  # the record's resource.
  defp comment_resource(d, nil, resource) do
    resource
    |> Ash.Resource.Info.relationships()
    |> Enum.find_value(fn rel ->
      if rel.type == :has_many and PyroManiac.Comments.comments?(rel.destination) and
           PyroManiac.Comments.relationship_to(rel.destination, resource),
         do: rel.destination
    end)
    |> case do
      nil ->
        error(
          d,
          "#{Schema.short(resource)} has no `has_many` to a comment resource (`PyroManiac.Comments`): add one, or name the comment resource: `:comments={{batch, MyApp.Production.Comment}}`."
        )

      comments ->
        {:ok, comments}
    end
  end

  defp comment_resource(d, named, resource) do
    with {:ok, comments} <- named_resource(d, named, PyroManiac.Comments) do
      if PyroManiac.Comments.relationship_to(comments, resource),
        do: {:ok, comments},
        else:
          error(
            d,
            "#{Schema.short(comments)} has no comments on #{Schema.short(resource)}: add it to `on` of its `comments` section."
          )
    end
  end

  defp parent_field(comments, name),
    do: Schema.client_name(Ash.Resource.Info.relationship(comments, name).source_attribute)

  defp notifications_info(d, notifications, pages) do
    subjects = PyroManiac.Notifications.on(notifications)

    unknown =
      for {name, _page} <- pages, not Keyword.has_key?(subjects, name), do: name

    if unknown == [] do
      with {:ok, rpcs} <-
             rpcs(d, notifications,
               unread: :unread,
               mark_read: :mark_read,
               mark_all_read: :mark_all_read
             ) do
        {:ok,
         %{
           resource: inspect(notifications),
           rpc: rpcs,
           subjects:
             for {name, page} <- pages do
               rel = Ash.Resource.Info.relationship(notifications, name)
               {Schema.client_name(rel.source_attribute), page}
             end
         }}
      end
    else
      error(
        d,
        "#{Schema.short(notifications)} has no subject #{Enum.map_join(unknown, ", ", &"`#{&1}`")}: its subjects are #{Enum.map_join(Keyword.keys(subjects), ", ", &"`#{&1}`")}."
      )
    end
  end

  defp rpcs(d, resource, actions) do
    found = for {key, action} <- actions, do: {key, action, Schema.rpc_function(resource, action)}

    case Enum.find(found, &(elem(&1, 2) == nil)) do
      nil ->
        {:ok, Map.new(found, fn {key, _action, rpc} -> {key, rpc} end)}

      {_key, action, nil} ->
        error(
          d,
          "`#{action}` of #{Schema.short(resource)} has no RPC action: add `expose #{inspect(action)}` to its `pyro_maniac` section, with `PyroManiac.Domain.Typescript` on its domain."
        )
    end
  end

  defp pages(d, list) when is_list(list) do
    pairs =
      for {name, page} <- list, is_atom(name) do
        {name, page_module(page)}
      end

    if pairs != [] and length(pairs) == length(list) and Enum.all?(pairs, &elem(&1, 1)),
      do: {:ok, pairs},
      else: pages(d, nil)
  end

  defp pages(d, _quoted),
    do:
      error(
        d,
        "`:notifications` takes a keyword of the subjects and their pages: `:notifications={[batch: BatchPage]}`."
      )

  defp page_module(module) when is_atom(module) and module not in [nil, true, false], do: module
  defp page_module({:__aliases__, _, parts}), do: Module.concat(parts)
  defp page_module(_quoted), do: nil

  # The attrs ---------------------------------------------------------------------------

  defp collection(d, node, env) do
    ir = env[:component] && env.component.(node.module)
    name = Schema.short(node.module)

    cond do
      ir == nil ->
        error(d, "#{name} is not a component that `:#{d.name}` knows.")

      ir.collections == [] ->
        error(d, "#{name} declares no `collection`, which `:#{d.name}` fills.")

      true ->
        prop = Atom.to_string(hd(ir.collections).name)

        if Enum.any?(node.attrs, &(&1.name == prop)),
          do: error(d, "`:#{d.name}` fills `#{prop}` of #{name}; remove `#{prop}=...`."),
          else: {:ok, prop}
    end
  end

  defp events(node, env) do
    ir = env.component.(node.module)
    Enum.map(ir.events, &Atom.to_string(&1.name))
  end

  # The props that the directive fills, at its place: those that the
  # component has and the template does not give.
  defp fill(d, node, env, value, state, props) do
    ir = env.component.(node.module)
    names = Enum.map(ir.props, &Atom.to_string(&1.name))
    [{collection, _} | _] = props
    hidden = PyroManiac.Template.Ash.hidden(d)

    attrs =
      for {prop, key} <- props,
          prop == collection or (prop in names and not Enum.any?(node.attrs, &(&1.name == prop))),
          do: hidden_attr(prop, hidden, key, d)

    {:ok, Extension.put(%{node | attrs: node.attrs ++ attrs}, %{d | value: value}),
     %{hidden => state}}
  end

  defp hidden_attr(prop, hidden, key, d) do
    meta = [line: d.line, column: d.column]
    quoted = {{:., meta, [{hidden, meta, nil}, key]}, [no_parens: true] ++ meta, []}

    %Attr{
      name: prop,
      value: %Expr{quoted: quoted, source: "#{hidden}.#{key}", line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }
  end

  defp error(%{line: line, column: column}, message),
    do: {:error, [%{line: line, column: column, message: message}]}
end
