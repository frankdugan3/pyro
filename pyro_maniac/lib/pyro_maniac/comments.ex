defmodule PyroManiac.Comments do
  @moduledoc """
  An Ash resource extension for the comments of records: the app owns the
  resource (its data layer, its extra fields), and the extension adds what
  the UI needs.

      defmodule MyApp.Production.Comment do
        use Ash.Resource,
          domain: MyApp.Production,
          data_layer: AshPostgres.DataLayer,
          extensions: [PyroManiac.Resource, PyroManiac.Comments],
          authorizers: [Ash.Policy.Authorizer]

        comments do
          on batch: MyApp.Production.Batch, recipe: MyApp.Production.Recipe
          author MyApp.Accounts.User
          notifications MyApp.Accounts.Notification
        end
      end

  One comment resource serves every commented resource: each in `on` is a
  nullable `belongs_to` (`batch`, `batch_id`), and a comment has exactly
  one of them. A new commented resource is a new column. A feed across
  resources ("my mentions") is one read.

  The extension adds (unless the resource has them):

  - the attributes `id`, `body` (Markdown), `mentions` (the ids of the
    mentioned users), `edited_at`, `deleted_at` and the timestamps;
  - `belongs_to :author` (the actor, set on create), `belongs_to :parent`
    (a reply's comment), and a `belongs_to` for each resource of `on`;
  - the calculations `author_name` (the author's `author_label` field)
    `body_html` (the body's Markdown as sanitized HTML, each mention a
    link to `mention_href`, `PyroManiac.Comments.Markdown`) and `mentioned_people` (the ids
    and names of the mentioned people);
  - the actions `read` (primary), `thread` (a record's comments, oldest
    first), `create` (exactly one commented record, a body), `edit` (the
    body, marked edited), `delete` (marks it deleted and clears its
    body; the thread keeps its place) and `people` (a generic action: the
    people to mention whose `author_label` contains the `query`, ignoring
    case, 10 at a time, read with the actor, `PyroManiac.Comments.People`);
  - policies (with `Ash.Policy.Authorizer`): a comment is read by who may
    read its record (`exists(batch, true)`, the record's read policies
    apply); a signed-in user comments and searches people; authors edit
    and delete their own.

  With AshStorage and a `has_many_attached` (`files`), a comment has files:
  the composer uploads them before the comment exists
  (`PyroManiac.Storage.upload/3`), and `create` takes their blob ids in
  `files_blob_ids` and attaches them (`PyroManiac.Storage.AttachBlobs`). An
  app's own `create` must do the same; else it is a compile error with the
  fix.

  With `notifications`, a resource with `PyroManiac.Notifications` that has
  the same commented resources, each mentioned user gets a notification
  (`kind` `"mentioned"`).
  """
  @moduledoc group: "PyroManiac.Resource"

  @comments %Spark.Dsl.Section{
    name: :comments,
    describe: "Store the comments of records in this resource.",
    schema: [
      on: [
        type: :keyword_list,
        required: true,
        doc:
          "The commented resources by the name of the relationship to each: `on batch: MyApp.Batch`."
      ],
      author: [
        type: :atom,
        required: true,
        doc: "The resource of the authors (the actor). Adds `belongs_to :author`."
      ],
      author_label: [
        type: :atom,
        default: :name,
        doc: "The field of the author that names them (`author_name`)."
      ],
      notifications: [
        type: :atom,
        doc:
          "A resource with `PyroManiac.Notifications`: each mentioned user gets a notification."
      ],
      mention_href: [
        type: :string,
        doc:
          "Where a mention in a body links to, with `:id` the person's id (`\"/people/:id\"`). Without it, a mention is plain text."
      ]
    ]
  }

  use Spark.Dsl.Extension,
    sections: [@comments],
    transformers: [PyroManiac.Comments.Transformers.Setup]

  @doc "Whether a module is a resource with `PyroManiac.Comments`."
  def comments?(module) do
    Code.ensure_loaded?(module) and Ash.Resource.Info.resource?(module) and
      __MODULE__ in Spark.extensions(module)
  end

  @doc "The commented resources of a comment resource, `[{relationship, resource}]`."
  def on(resource), do: Spark.Dsl.Extension.get_opt(resource, [:comments], :on, [])

  @doc "The relationship of a comment resource to `commented` (a resource of its `on`), or nil."
  def relationship_to(resource, commented) do
    Enum.find_value(on(resource), fn {name, r} -> if r == commented, do: name end)
  end

  @doc "The field of the author resource that names a person (`author_label`)."
  def author_label(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:comments], :author_label, :name)

  @doc "Where a mention links to (`mention_href`), or nil."
  def mention_href(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:comments], :mention_href, nil)

  @doc """
  The argument of `create` that takes the uploaded files of an attachment
  (their blob ids).

      iex> PyroManiac.Comments.blob_ids_argument(:files)
      :files_blob_ids
  """
  def blob_ids_argument(files), do: :"#{files}_blob_ids"

  @doc "The notification resource of a comment resource, or nil."
  def notifications(resource),
    do: Spark.Dsl.Extension.get_opt(resource, [:comments], :notifications, nil)
end

defmodule PyroManiac.Comments.Transformers.Setup do
  @moduledoc false

  # Adds the attributes, the relationships, the actions and the policies of
  # a comment resource (`PyroManiac.Comments`).

  use Spark.Dsl.Transformer

  alias Ash.Resource.Builder
  alias PyroManiac.Dsl.Policies
  alias Spark.Dsl.Transformer

  @impl true
  def before?(Ash.Resource.Transformers.DefaultAccept), do: true
  def before?(Ash.Resource.Transformers.SetPrimaryActions), do: true
  def before?(Ash.Resource.Transformers.BelongsToAttribute), do: true
  def before?(Ash.Resource.Transformers.SetRelationshipSource), do: true
  def before?(Ash.Resource.Transformers.ValidateRelationshipAttributes), do: true
  def before?(module), do: Policies.authorizer_transformer?(module)

  @impl true
  def transform(dsl) do
    on = Transformer.get_option(dsl, [:comments], :on)
    author = Transformer.get_option(dsl, [:comments], :author)
    label = Transformer.get_option(dsl, [:comments], :author_label) || :name
    module = Transformer.get_persisted(dsl, :module)
    fks = Enum.map(on, fn {name, _} -> :"#{name}_id" end)

    dsl
    |> Builder.add_new_attribute(:id, :uuid,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true,
      writable?: false
    )
    |> Builder.add_new_attribute(:body, :string,
      public?: true,
      constraints: [trim?: true, allow_empty?: false, max_length: 10_000],
      description: "The text, in Markdown; nil once deleted."
    )
    |> Builder.add_new_attribute(:mentions, {:array, :uuid},
      allow_nil?: false,
      default: [],
      public?: true,
      description: "The ids of the mentioned users."
    )
    |> Builder.add_new_attribute(:edited_at, :utc_datetime_usec, public?: true)
    |> Builder.add_new_attribute(:deleted_at, :utc_datetime_usec, public?: true)
    |> Builder.add_new_create_timestamp(:inserted_at, public?: true)
    |> Builder.add_new_update_timestamp(:updated_at, public?: true)
    |> Builder.add_new_relationship(:belongs_to, :author, author, public?: true)
    |> Builder.add_new_relationship(:belongs_to, :parent, module, public?: true)
    |> parents(on)
    |> Builder.add_new_calculation(:author_name, :string, Ash.Expr.ref([:author], label),
      public?: true,
      description: "The name of the author."
    )
    |> Builder.add_new_calculation(:body_html, :string, PyroManiac.Comments.BodyHtml,
      public?: true,
      description: "The body as sanitized HTML (Markdown), each mention a link."
    )
    |> Builder.add_new_calculation(
      :mentioned_people,
      {:array, :map},
      PyroManiac.Comments.MentionedPeople,
      public?: true,
      description: "The mentioned people that the reader may read: `%{\"id\", \"name\"}`."
    )
    |> actions(fks, files(dsl))
    |> attaches_files(files(dsl), module)
    |> policies(on)
  end

  # The files of a comment: the first `has_many_attached` of AshStorage, or nil.
  defp files(dsl) do
    if AshStorage in Transformer.get_persisted(dsl, :extensions, []) do
      Enum.find_value(Transformer.get_entities(dsl, [:storage]), fn
        %{type: :many, name: name} -> name
        _ -> nil
      end)
    end
  end

  # The create must attach the files that the composer uploaded before the
  # comment existed (`PyroManiac.Storage.AttachBlobs`); the one that this
  # adds does, an app's own must too.
  defp attaches_files({:ok, dsl}, files, module), do: attaches_files(dsl, files, module)
  defp attaches_files({:error, _} = error, _files, _module), do: error
  defp attaches_files(dsl, nil, _module), do: {:ok, dsl}

  defp attaches_files(dsl, files, module) do
    argument = PyroManiac.Comments.blob_ids_argument(files)

    create =
      Enum.find(
        Transformer.get_entities(dsl, [:actions]),
        &(&1.type == :create and &1.name == :create)
      )

    attaches? =
      create != nil and
        Enum.any?(create.arguments, &(&1.name == argument)) and
        Enum.any?(create.changes, fn
          %{change: {PyroManiac.Storage.AttachBlobs, opts}} ->
            opts[:argument] == argument and opts[:attachment] == files

          _ ->
            false
        end)

    if attaches? do
      {:ok, dsl}
    else
      {:error,
       PyroManiac.Dsl.Error.build(
         module: module,
         path: [:actions, :create],
         why:
           "The comments of #{inspect(module)} have files (`#{files}`), which the composer uploads before the comment exists, and its `create` does not attach them.",
         fix:
           "Add to the `create` action `argument #{inspect(argument)}, {:array, :uuid}, default: []` and `change {PyroManiac.Storage.AttachBlobs, argument: #{inspect(argument)}, attachment: #{inspect(files)}}`, or remove your `create` so that PyroManiac.Comments adds it."
       )}
    end
  end

  defp parents(dsl, on) do
    Enum.reduce(on, dsl, fn {name, resource}, dsl ->
      Builder.add_new_relationship(dsl, :belongs_to, name, resource, public?: true)
    end)
  end

  defp actions(dsl, fks, files) do
    {:ok, relate} =
      Builder.build_action_change(
        Ash.Resource.Change.Builtins.relate_actor(:author, allow_nil?: false)
      )

    {:ok, one_parent} =
      Builder.build_action_validation(
        {Ash.Resource.Validation.Present, attributes: fks, exactly: 1},
        message: "a comment is on exactly one record"
      )

    {:ok, body} =
      Builder.build_action_validation(
        {Ash.Resource.Validation.Present, attributes: [:body], at_least: 1}
      )

    {:ok, notify} = Builder.build_action_change(PyroManiac.Comments.Changes.NotifyMentions)

    {:ok, edited} =
      Builder.build_action_change(
        Ash.Resource.Change.Builtins.set_attribute(:edited_at, &DateTime.utc_now/0)
      )

    deleted =
      for change <- [
            Ash.Resource.Change.Builtins.set_attribute(:deleted_at, &DateTime.utc_now/0),
            Ash.Resource.Change.Builtins.set_attribute(:body, nil),
            Ash.Resource.Change.Builtins.set_attribute(:mentions, [])
          ] do
        {:ok, built} = Builder.build_action_change(change)
        built
      end

    dsl
    |> Builder.add_new_action(:read, :read,
      primary?: true,
      pagination:
        Builder.build_pagination(
          offset?: true,
          countable: true,
          required?: false,
          default_limit: 100
        )
    )
    |> Builder.add_new_action(:read, :thread,
      description: "The comments of a record, oldest first.",
      preparations: [
        Builder.build_preparation(
          {Ash.Resource.Preparation.Build, options: [sort: [inserted_at: :asc]]}
        )
      ],
      pagination:
        Builder.build_pagination(
          offset?: true,
          countable: true,
          required?: false,
          default_limit: 100
        )
    )
    |> Builder.add_new_action(
      :create,
      :create,
      [
        primary?: true,
        accept: [:body, :mentions, :parent_id | fks],
        changes: [one_parent, body, relate | attach_files(files)] ++ [notify]
      ] ++ file_arguments(files)
    )
    |> Builder.add_new_action(:update, :edit,
      primary?: true,
      description: "Changes the body; the comment is marked edited.",
      accept: [:body, :mentions],
      require_atomic?: false,
      changes: [body, edited, notify]
    )
    |> Builder.add_new_action(:update, :delete,
      description: "Marks the comment deleted and clears its body.",
      accept: [],
      require_atomic?: false,
      changes: deleted
    )
    |> Builder.add_new_action(:action, :people,
      description:
        "The people to mention whose name contains the query, ignoring case, 10 at a time.",
      returns: {:array, :map},
      constraints: [
        items: [
          fields: [
            id: [type: :string, allow_nil?: false],
            name: [type: :string, allow_nil?: false]
          ]
        ]
      ],
      arguments: [query_argument()],
      run: PyroManiac.Comments.People
    )
  end

  # The files of a new comment: the ids of the blobs that the composer
  # uploaded (`PyroManiac.Storage.upload/3`), attached after the create.
  defp attach_files(nil), do: []

  defp attach_files(files) do
    {:ok, change} =
      Builder.build_action_change(
        {PyroManiac.Storage.AttachBlobs,
         argument: PyroManiac.Comments.blob_ids_argument(files), attachment: files}
      )

    [change]
  end

  defp file_arguments(nil), do: []

  defp file_arguments(files) do
    {:ok, argument} =
      Builder.build_action_argument(PyroManiac.Comments.blob_ids_argument(files), {:array, :uuid},
        default: [],
        constraints: [max_length: 20],
        description: "The files that the composer uploaded for the comment (their blob ids)."
      )

    [arguments: [argument]]
  end

  defp query_argument do
    {:ok, argument} =
      Builder.build_action_argument(:query, :string,
        allow_nil?: false,
        constraints: [max_length: 100]
      )

    argument
  end

  defp policies({:ok, dsl}, on), do: policies(dsl, on)
  defp policies({:error, _} = error, _on), do: error

  defp policies(dsl, on) do
    read_checks =
      Enum.map(on, fn {name, resource} ->
        {PyroManiac.Comments.Checks.CanReadRecord, relationship: name, resource: resource}
      end)

    Policies.add(dsl, [
      {[{Ash.Policy.Check.ActionType, type: [:read]}], read_checks,
       "A comment is read by who may read its record."},
      {[{Ash.Policy.Check.ActionType, type: [:create]}], [Ash.Policy.Check.ActorPresent],
       "A signed-in user comments."},
      {[{Ash.Policy.Check.Action, action: [:people]}], [Ash.Policy.Check.ActorPresent],
       "A signed-in user searches the people to mention."},
      {[{Ash.Policy.Check.Action, action: [:edit, :delete]}],
       [{Ash.Policy.Check.RelatesToActorVia, relationship_path: [:author]}],
       "Authors edit and delete their own comments."}
    ])
  end
end

defmodule PyroManiac.Comments.Changes.NotifyMentions do
  @moduledoc """
  After a comment is created or edited, each newly mentioned user (not the
  author) gets a notification of kind `"mentioned"` (its values `author`
  and `excerpt`, the start of the body) on the comment's record,
  through the `notify` action of the comment resource's `notifications`
  (`PyroManiac.Notifications`), with the actor of the comment.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, context) do
    case PyroManiac.Comments.notifications(changeset.resource) do
      nil ->
        changeset

      notifications ->
        before = if changeset.data, do: List.wrap(Map.get(changeset.data, :mentions)), else: []

        Ash.Changeset.after_action(changeset, fn _changeset, comment ->
          {:ok, comment, notify(notifications, comment, before, context)}
        end)
    end
  end

  defp notify(notifications, comment, before, context) do
    actor = context.actor
    author_id = actor && Map.get(actor, :id)
    mentioned = Enum.uniq(List.wrap(comment.mentions)) -- [author_id | List.wrap(before)]
    subject = subject(notifications, comment)

    if mentioned != [] and subject != nil do
      author = author_name(comment, context)

      inputs =
        for id <- mentioned do
          Map.merge(subject, %{
            recipient_id: id,
            kind: "mentioned",
            values: %{"author" => author, "excerpt" => excerpt(comment.body)}
          })
        end

      PyroManiac.Notifications.Notify.create!(inputs, notifications, actor, context)
    else
      []
    end
  end

  defp author_name(comment, context) do
    case Ash.load(comment, [:author_name], Ash.Context.to_opts(context)) do
      {:ok, %{author_name: name}} when is_binary(name) -> name
      _ -> ""
    end
  end

  # The subject of the notification: the comment's record, by the same name.
  defp subject(notifications, comment) do
    names = Keyword.keys(PyroManiac.Notifications.on(notifications))

    Enum.find_value(PyroManiac.Comments.on(comment.__struct__), fn {name, _} ->
      id = Map.get(comment, :"#{name}_id")
      if id && name in names, do: %{:"#{name}_id" => id}
    end)
  end

  defp excerpt(nil), do: ""

  defp excerpt(body) do
    text = body |> String.replace(~r/\s+/, " ") |> String.trim()
    if String.length(text) > 80, do: String.slice(text, 0, 79) <> "…", else: text
  end
end

defmodule PyroManiac.Comments.People do
  @moduledoc """
  The generic action `people` of a comment resource (`PyroManiac.Comments`):
  the people whose `author_label` contains the `query`, ignoring case
  (`contains(type(label, :ci_string), query)`), by their label, 10 at a
  time: `[%{id: id, name: name}]`. It reads the primary read of the author
  resource with the actor, so its policies apply.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  @limit 10

  @impl true
  def run(input, _opts, context) do
    resource = input.resource
    author = Ash.Resource.Info.relationship(resource, :author).destination
    label = PyroManiac.Comments.author_label(resource)
    read = Ash.Resource.Info.primary_action!(author, :read)
    query = input.arguments.query
    opts = Ash.Context.to_opts(context)

    author
    |> Ash.Query.for_read(read.name, %{}, opts)
    |> Ash.Query.filter(contains(type(^Ash.Expr.ref(label), :ci_string), ^query))
    |> Ash.Query.sort([{label, :asc}])
    |> Ash.Query.limit(@limit)
    |> Ash.Query.load(label)
    |> Ash.read(opts)
    |> case do
      {:ok, people} ->
        {:ok, Enum.map(people, &%{id: to_string(&1.id), name: to_string(Map.get(&1, label))})}

      {:error, error} ->
        {:error, error}
    end
  end
end

defmodule PyroManiac.Comments.BodyHtml do
  @moduledoc """
  The calculation `body_html` of a comment resource (`PyroManiac.Comments`):
  the body as sanitized HTML (`PyroManiac.Comments.Markdown`), each
  mention of a person in `mentions` a link. The names of the mentioned
  people are read with the actor (the policies of the author resource
  apply); a person the actor may not read is not linked.
  """
  use Ash.Resource.Calculation

  require Ash.Query

  @impl true
  def load(_query, _opts, _context), do: [:body, :mentions]

  @impl true
  def calculate([], _opts, _context), do: {:ok, []}

  def calculate([first | _] = records, _opts, context) do
    resource = first.__struct__
    names = names(resource, Enum.flat_map(records, &List.wrap(&1.mentions)), context)
    href = PyroManiac.Comments.mention_href(resource)

    {:ok,
     Enum.map(records, fn record ->
       mentions = for id <- List.wrap(record.mentions), name = names[id], do: {id, name}
       PyroManiac.Comments.Markdown.html(record.body, mentions, href)
     end)}
  end

  @doc false
  def names(_resource, [], _context), do: %{}

  def names(resource, ids, context) do
    author = Ash.Resource.Info.relationship(resource, :author).destination
    label = PyroManiac.Comments.author_label(resource)
    ids = Enum.uniq(ids)

    author
    |> Ash.Query.filter(id in ^ids)
    |> then(fn query ->
      if Ash.Resource.Info.attribute(author, label),
        do: Ash.Query.select(query, [label]),
        else: Ash.Query.load(query, [label])
    end)
    |> Ash.read(Ash.Context.to_opts(context))
    |> case do
      {:ok, people} -> Map.new(people, &{&1.id, to_string(Map.get(&1, label))})
      _ -> %{}
    end
  end
end

defmodule PyroManiac.Comments.MentionedPeople do
  @moduledoc """
  The calculation `mentioned_people` of a comment resource
  (`PyroManiac.Comments`): `[%{"id" => id, "name" => name}]` of the
  mentioned people that the actor may read, so an edit keeps them.
  """
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _opts, _context), do: [:mentions]

  @impl true
  def calculate([], _opts, _context), do: {:ok, []}

  def calculate([first | _] = records, _opts, context) do
    ids = Enum.flat_map(records, &List.wrap(&1.mentions))
    names = PyroManiac.Comments.BodyHtml.names(first.__struct__, ids, context)

    {:ok,
     Enum.map(records, fn record ->
       for id <- List.wrap(record.mentions),
           name = names[id],
           do: %{"id" => id, "name" => name}
     end)}
  end
end

defmodule PyroManiac.Comments.Checks.CanReadRecord do
  @moduledoc """
  The read policy of a comment resource (`PyroManiac.Comments`): a comment
  on a record of `resource` (by `relationship`) is read by who may read the
  record. The record's own read policies give the filter (as the actor
  reads the resource with its primary read), which applies inside
  `exists(relationship, ...)`; a filter in a policy is not itself
  authorized, so it carries the record's.
  """
  use Ash.Policy.FilterCheck

  require Ash.Query

  @impl true
  def describe(opts), do: "the actor may read the #{opts[:relationship]} of the comment"

  @impl true
  def filter(actor, _authorizer, opts) do
    relationship = opts[:relationship]
    resource = opts[:resource]
    action = Ash.Resource.Info.primary_action!(resource, :read)

    query = Ash.Query.new(resource) |> Ash.Query.set_context(%{private: %{actor: actor}})

    case Ash.can({query, action.name}, actor,
           alter_source?: true,
           run_queries?: false,
           maybe_is: false,
           return_forbidden_error?: false,
           pre_flight?: false
         ) do
      {:ok, true, %Ash.Query{filter: nil}} -> Ash.Query.Exists.new([relationship], true)
      {:ok, true, %Ash.Query{filter: filter}} -> Ash.Query.Exists.new([relationship], filter)
      {:ok, true} -> Ash.Query.Exists.new([relationship], true)
      _ -> false
    end
  end
end
