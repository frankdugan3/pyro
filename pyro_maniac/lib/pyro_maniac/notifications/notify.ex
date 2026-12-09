defmodule PyroManiac.Notifications.Notify do
  @moduledoc """
  A rule that notifies users when a record changes: an Ash change on the
  subject's actions, with Ash's own `where` for the condition.

      changes do
        change {PyroManiac.Notifications.Notify,
                in: MyApp.Accounts.Notification,
                kind: "assigned",
                to: [:brewer, :user],
                changing: :brewer_id},
               on: [:create, :update]
      end

  When the action changes the attribute `changing` (or always, without
  it), after the action the users at the relationship path `to` of the record
  (a `belongs_to` chain that ends at the recipient resource of `in`; a nil
  link notifies no one) get a notification of `kind` with the values
  `%{"label" => ...}` (the record's `default_label`), through the `notify`
  action of `in` with the action's actor. Its text is the message of the
  kind (`kinds` of `PyroManiac.Notifications`), built when it is read, in
  the reader's locale. The actor is not notified of their own change. The subject is the record, by the relationship of `in` to its
  resource (`on` of `PyroManiac.Notifications`).
  """
  use Ash.Resource.Change

  @impl true
  def init(opts) do
    cond do
      not is_atom(opts[:in]) or is_nil(opts[:in]) ->
        {:error, "`in` names the notification resource (`PyroManiac.Notifications`)."}

      not is_binary(opts[:kind]) ->
        {:error, "`kind` is the kind of the notification, a string: `kind: \"assigned\"`."}

      opts[:to] in [nil, []] ->
        {:error, "`to` is the path to the recipients: `to: [:brewer, :user]`."}

      Keyword.has_key?(opts, :text) ->
        {:error,
         "`text` is not an option: the message of a kind is in `kinds` of the notification resource (`kinds assigned: \"You brew %{label}.\"`)."}

      true ->
        {:ok, Keyword.update!(opts, :to, &List.wrap/1)}
    end
  end

  @impl true
  def change(changeset, opts, context) do
    if changing?(changeset, opts[:changing]) do
      Ash.Changeset.after_action(changeset, fn _changeset, record ->
        {:ok, record, notify(record, opts, context)}
      end)
    else
      changeset
    end
  end

  # `changing: :brewer_id` (Ash's `where: changing(...)` cannot be checked
  # in an atomic update; this can).
  defp changing?(_changeset, nil), do: true

  defp changing?(changeset, field) do
    Ash.Changeset.changing_attribute?(changeset, field) or
      Keyword.has_key?(changeset.atomics, field)
  end

  @impl true
  def atomic(changeset, opts, context), do: {:ok, change(changeset, opts, context)}

  defp notify(record, opts, context) do
    resource = record.__struct__
    notifications = opts[:in]
    actor = context.actor
    actor_id = actor && Map.get(actor, :id)

    subject =
      Enum.find_value(PyroManiac.Notifications.on(notifications), fn {name, r} ->
        if r == resource, do: %{:"#{name}_id" => record.id}
      end) || %{}

    loads = load_path(opts[:to])
    label = PyroManiac.Resource.Info.default_label(resource) || :id
    loaded = Ash.load!(record, Enum.uniq([label | loads]), Ash.Context.to_opts(context))

    values = %{"label" => to_string(Map.get(loaded, label) || "")}

    recipients =
      loaded
      |> at_path(opts[:to])
      |> Enum.reject(&(is_nil(&1) or &1 == actor_id))
      |> Enum.uniq()

    if recipients != [] do
      inputs =
        for id <- recipients,
            do: Map.merge(subject, %{recipient_id: id, kind: opts[:kind], values: values})

      create!(inputs, notifications, actor, context)
    else
      []
    end
  end

  @doc """
  Creates the notifications of `inputs` with the `notify` action of the
  notification resource, and returns Ash's notifications of the creates
  (`return_notifications?`). An after-action hook returns them
  (`{:ok, record, notifications}`), so Ash sends them (PubSub) when the
  action that caused them commits, also inside another action's transaction.
  """
  def create!(inputs, notifications, actor, context) do
    result =
      Ash.bulk_create!(inputs, notifications, :notify,
        actor: actor,
        tenant: context.tenant,
        return_errors?: true,
        stop_on_error?: true,
        return_notifications?: true
      )

    result.notifications || []
  end

  # `[:brewer, :user]` loads `brewer: [:user]`; the last link's id is the
  # recipient's (`user_id` of the brewer).
  defp load_path([_last]), do: []
  defp load_path([first | rest]), do: [{first, load_path(rest)}]

  defp at_path(nil, _path), do: []

  defp at_path(record, [last]) do
    rel = Ash.Resource.Info.relationship(record.__struct__, last)
    [Map.get(record, rel.source_attribute)]
  end

  defp at_path(record, [first | rest]) do
    case Map.get(record, first) do
      list when is_list(list) -> Enum.flat_map(list, &at_path(&1, rest))
      %Ash.NotLoaded{} -> []
      other -> at_path(other, rest)
    end
  end
end
