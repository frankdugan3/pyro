defmodule PyroManiac.Notifications do
  @moduledoc """
  An Ash resource extension for the notifications of users: the app owns
  the resource, and the extension adds what the UI needs.

      defmodule MyApp.Accounts.Notification do
        use Ash.Resource,
          domain: MyApp.Accounts,
          data_layer: AshPostgres.DataLayer,
          extensions: [PyroManiac.Resource, PyroManiac.Notifications],
          authorizers: [Ash.Policy.Authorizer]

        notifications do
          recipient MyApp.Accounts.User
          on batch: MyApp.Production.Batch
          kinds assigned: "You brew %{label}."
        end
      end

  A notification has a recipient, a subject (one of the records of `on`, a
  nullable `belongs_to` each, as `PyroManiac.Comments`), a `kind`, its
  `values` and `read_at`. Its `text` is built when it is read, in the
  reader's locale: the message of its kind (`kinds`, a Gettext `msgid` of
  the domain `pyro_maniac`, `PyroManiac.Gettext`) with its values
  (`%{label}`). The kind `mentioned` (a mention in a comment,
  `PyroManiac.Comments`) has its message unless `kinds` gives one. The
  extension adds (unless the resource has them):

  - the attributes `id`, `kind`, `values`, `read_at` and `inserted_at`,
    and the calculation `text` (`text/3`);
  - `belongs_to :recipient`, and a `belongs_to` for each resource of `on`;
  - the actions `read` (primary), `unread` (the actor's unread
    notifications, newest first), `notify` (a create: the app's Ash code,
    mentions of `PyroManiac.Comments`, and the rules of
    `PyroManiac.Notifications.Notify` call it), `mark_read` and
    `mark_all_read` (the actor's own);
  - policies (with `Ash.Policy.Authorizer`): users read and mark their own
    notifications; a signed-in user's action may notify.

  Do not expose `notify` to the browser.
  """
  @moduledoc group: "PyroManiac.Resource"

  @notifications %Spark.Dsl.Section{
    name: :notifications,
    describe: "Store the notifications of users in this resource.",
    schema: [
      recipient: [
        type: :atom,
        required: true,
        doc: "The resource of the recipients (the actors). Adds `belongs_to :recipient`."
      ],
      on: [
        type: :keyword_list,
        default: [],
        doc:
          "The subjects by the name of the relationship to each: `on batch: MyApp.Batch`. A notification has at most one."
      ],
      kinds: [
        type: :keyword_list,
        default: [],
        doc:
          "The message of each kind, a `msgid` with the notification's values: `kinds assigned: \"You brew %{label}.\"`. `mentioned` has `\"%{author} mentioned you: %{excerpt}\"`, `export_ready` `\"Your export %{label} is ready.\"` and `export_failed` `\"Your export %{label} failed.\"` unless given."
      ]
    ]
  }

  @mentioned "%{author} mentioned you: %{excerpt}"
  # The kinds of `PyroManiac.Exports`.
  @export_ready "Your export %{label} is ready."
  @export_failed "Your export %{label} failed."

  use Spark.Dsl.Extension,
    sections: [@notifications],
    transformers: [PyroManiac.Notifications.Transformers.Setup]

  @doc "Whether a module is a resource with `PyroManiac.Notifications`."
  def notifications?(module) do
    Code.ensure_loaded?(module) and Ash.Resource.Info.resource?(module) and
      __MODULE__ in Spark.extensions(module)
  end

  @doc "The subjects of a notification resource, `[{relationship, resource}]`."
  def on(resource), do: Spark.Dsl.Extension.get_opt(resource, [:notifications], :on, [])

  @doc """
  The messages of the kinds of a notification resource, `[{kind, msgid}]`:
  its `kinds`, and `mentioned`, `export_ready` and `export_failed`.
  """
  def kinds(resource) do
    resource
    |> Spark.Dsl.Extension.get_opt([:notifications], :kinds, [])
    |> Keyword.put_new(:mentioned, @mentioned)
    |> Keyword.put_new(:export_ready, @export_ready)
    |> Keyword.put_new(:export_failed, @export_failed)
  end

  @doc """
  The text of a notification of `kind` with `values` (string or atom
  keys), in the locale of the process (`PyroManiac.Gettext.t/2`): the
  message of the kind, or the kind itself when the resource has no message
  for it.

      iex> PyroManiac.Notifications.text([assigned: "You brew %{label}."], "assigned", %{"label" => "B-1"})
      "You brew B-1."
  """
  def text(resource_or_kinds, kind, values)

  def text(kinds, kind, values) when is_list(kinds) do
    case Enum.find(kinds, fn {name, _} -> Atom.to_string(name) == to_string(kind) end) do
      nil ->
        to_string(kind)

      {_name, msgid} ->
        values = values || %{}

        bindings =
          for [_, name] <- Regex.scan(~r/%\{(\w+)\}/, msgid), into: %{} do
            {String.to_atom(name),
             to_string(Map.get(values, name) || Map.get(values, String.to_atom(name)) || "")}
          end

        PyroManiac.Gettext.t(msgid, bindings)
    end
  end

  def text(resource, kind, values), do: text(kinds(resource), kind, values)
end

defmodule PyroManiac.Notifications.Text do
  @moduledoc """
  The calculation `text` of a notification resource
  (`PyroManiac.Notifications`): the message of its kind with its values,
  in the locale of the process that reads it.
  """
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _opts, _context), do: [:kind, :values]

  @impl true
  def calculate(records, opts, _context) do
    kinds = PyroManiac.Notifications.kinds(opts[:resource])
    {:ok, Enum.map(records, &PyroManiac.Notifications.text(kinds, &1.kind, &1.values))}
  end
end

defmodule PyroManiac.Notifications.Transformers.Setup do
  @moduledoc false

  use Spark.Dsl.Transformer

  import Ash.Expr, only: [expr: 1, actor: 1]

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
    recipient = Transformer.get_option(dsl, [:notifications], :recipient)
    on = Transformer.get_option(dsl, [:notifications], :on) || []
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
    |> Builder.add_new_attribute(:kind, :string,
      allow_nil?: false,
      public?: true,
      description: "What happened: `mentioned`, `assigned`."
    )
    |> Builder.add_new_attribute(:values, :map,
      allow_nil?: false,
      default: %{},
      public?: true,
      description: "The values of the message of the kind: `%{label: \"B-2026-040\"}`."
    )
    |> Builder.add_new_calculation(
      :text,
      :string,
      {PyroManiac.Notifications.Text, resource: module},
      public?: true,
      description: "The message of the kind with the values, in the reader's locale."
    )
    |> Builder.add_new_attribute(:read_at, :utc_datetime_usec, public?: true)
    |> Builder.add_new_create_timestamp(:inserted_at, public?: true)
    |> Builder.add_new_relationship(:belongs_to, :recipient, recipient,
      public?: true,
      allow_nil?: false
    )
    |> subjects(on)
    |> actions(fks)
    |> policies()
  end

  defp subjects(dsl, on) do
    Enum.reduce(on, dsl, fn {name, resource}, dsl ->
      Builder.add_new_relationship(dsl, :belongs_to, name, resource, public?: true)
    end)
  end

  defp actions(dsl, fks) do
    {:ok, read_now} =
      Builder.build_action_change(
        Ash.Resource.Change.Builtins.set_attribute(:read_at, &DateTime.utc_now/0)
      )

    dsl
    |> Builder.add_new_action(:read, :read,
      primary?: true,
      pagination:
        Builder.build_pagination(
          offset?: true,
          countable: true,
          required?: false,
          default_limit: 25
        )
    )
    |> Builder.add_new_action(:read, :unread,
      description: "The actor's unread notifications, newest first.",
      preparations: [
        Builder.build_preparation(
          {Ash.Resource.Preparation.Build,
           options: [
             filter: expr(recipient_id == ^actor(:id) and is_nil(read_at)),
             sort: [inserted_at: :desc]
           ]}
        )
      ],
      pagination:
        Builder.build_pagination(
          offset?: true,
          countable: true,
          required?: false,
          default_limit: 25
        )
    )
    |> Builder.add_new_action(:create, :notify,
      primary?: true,
      accept: [:kind, :values, :recipient_id | fks]
    )
    |> Builder.add_new_action(:update, :mark_read,
      description: "The recipient has seen the notification.",
      accept: [],
      changes: [read_now]
    )
    |> Builder.add_new_action(:action, :mark_all_read,
      description: "Marks every unread notification of the actor read.",
      returns: :integer,
      run: PyroManiac.Notifications.MarkAllRead
    )
  end

  defp policies({:ok, dsl}), do: policies(dsl)
  defp policies({:error, _} = error), do: error

  defp policies(dsl) do
    Policies.add(dsl, [
      {[{Ash.Policy.Check.ActionType, type: [:read]}],
       [{Ash.Policy.Check.Expression, expr: expr(recipient_id == ^actor(:id))}],
       "Users read their own notifications."},
      {[{Ash.Policy.Check.Action, action: [:mark_read]}],
       [{Ash.Policy.Check.RelatesToActorVia, relationship_path: [:recipient]}],
       "Users mark their own notifications read."},
      {[{Ash.Policy.Check.Action, action: [:notify, :mark_all_read]}],
       [Ash.Policy.Check.ActorPresent], "A signed-in user's action notifies."}
    ])
  end
end

defmodule PyroManiac.Notifications.MarkAllRead do
  @moduledoc "The `mark_all_read` action: the actor's unread notifications are marked read (the count)."
  use Ash.Resource.Actions.Implementation

  @impl true
  def run(input, _opts, context) do
    opts = Ash.Context.to_opts(context)

    result =
      input.resource
      |> Ash.Query.for_read(:unread, %{}, opts)
      |> Ash.bulk_update(
        :mark_read,
        %{},
        Keyword.merge(opts,
          strategy: [:stream],
          allow_stream_with: :full_read,
          return_errors?: true,
          return_records?: true,
          return_notifications?: true
        )
      )

    # The notifications go back to the action, which sends them (PubSub)
    # after it commits.
    case result do
      %Ash.BulkResult{status: :success} = r ->
        {:ok, length(r.records || []), r.notifications || []}

      %Ash.BulkResult{errors: errors} ->
        {:error, errors}
    end
  end
end
