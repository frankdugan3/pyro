defmodule PyroManiac.Resource.Info do
  @moduledoc """
  Introspection helpers for the `PyroManiac.Resource` extension.
  """

  alias PyroManiac.Resource.Expose

  @doc "Returns the default label field for record display."

  def default_label(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:pyro_maniac], :default_label, nil)
  end

  @doc "The resource that stores the files of full exports (`export_files`), or nil."
  def export_files(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:pyro_maniac], :export_files, nil)
  end

  @doc "The version attribute of `conflicts` (`PyroManiac.Resource.Conflicts`), or nil."
  def version_attribute(resource) do
    resource
    |> Spark.Dsl.Extension.get_entities([:pyro_maniac])
    |> Enum.find_value(fn
      %PyroManiac.Resource.Conflicts{version: version} -> version
      _ -> nil
    end)
  end

  @doc "Returns the default label value for a given record, rendered through Presenter."

  def record_label(resource, record, scope \\ nil) do
    field = default_label(resource)
    value = field && Map.get(record, field)

    if value do
      PyroManiac.Presenter.present(value, scope)
    else
      to_string(record.id)
    end
  end

  @doc """
  The exposed actions of a resource: one `PyroManiac.Resource.Expose` for each
  action, with expanded field lists (refer to `expand_field_list/2`).
  """

  def exposed(resource) do
    resource
    |> Spark.Dsl.Extension.get_entities([:pyro_maniac])
    |> Enum.filter(&match?(%Expose{}, &1))
    |> Enum.map(fn expose ->
      %{
        expose
        | loads: expand_field_list(resource, expose.loads, :loads),
          filter: expand_field_list(resource, expose.filter, :filter),
          sort: expand_field_list(resource, expose.sort, :sort)
      }
    end)
  end

  @doc """
  Expands a field list of `expose` for an option (`:loads`, `:filter`, or
  `:sort`): `:*` gives the fields of `public_fields/2`; a relationship atom
  gives the relationship with `:*` of its resource (one level; in `:loads`,
  an AshStorage attachment also with `:*` of its blob); a
  relationship with a field list is expanded with its resource.
  """

  def expand_field_list(resource, list, option \\ :loads) do
    list
    |> List.wrap()
    |> Enum.flat_map(&expand_item(resource, &1, option))
    |> Enum.uniq()
  end

  defp expand_item(resource, :*, option), do: public_fields(resource, option)

  defp expand_item(resource, {name, nested}, option) when is_atom(name) and is_list(nested) do
    case Ash.Resource.Info.relationship(resource, name) do
      %{destination: destination} -> [{name, expand_field_list(destination, nested, option)}]
      nil -> [{name, nested}]
    end
  end

  defp expand_item(resource, name, option) when is_atom(name) do
    case Ash.Resource.Info.relationship(resource, name) do
      %{destination: destination} ->
        [{name, public_fields(destination, option) ++ blob(destination, option)}]

      nil ->
        [name]
    end
  end

  defp expand_item(_resource, item, _option), do: [item]

  # The attachments of AshStorage load their blob too (the file's name,
  # size and type).
  defp blob(destination, :loads) do
    with true <- Code.ensure_loaded?(AshStorage.AttachmentResource),
         true <- AshStorage.AttachmentResource in Spark.extensions(destination),
         %{destination: blob} <- Ash.Resource.Info.public_relationship(destination, :blob) do
      [{:blob, public_fields(blob, :loads)}]
    else
      _ -> []
    end
  end

  defp blob(_destination, _option), do: []

  @doc """
  The fields of `:*` for an option: the public attributes, calculations, and
  aggregates of the resource. For `:filter`, without the fields with
  `filterable? false`; for `:sort`, without the fields with `sortable?
  false`: Ash refuses them. To keep a field (for example a password) out of
  each filter and sort, also through RPC, set `filterable? false` and
  `sortable? false` on it.
  """

  def public_fields(resource, option \\ :loads) do
    (Ash.Resource.Info.public_attributes(resource) ++
       Ash.Resource.Info.public_calculations(resource) ++
       Ash.Resource.Info.public_aggregates(resource))
    |> Enum.filter(&usable?(&1, option))
    |> Enum.map(& &1.name)
  end

  @doc """
  Whether a field can be in an option: for `:filter`, not `filterable?
  false`; for `:sort`, not `sortable? false`.
  """

  def usable?(field, :filter), do: Map.get(field, :filterable?, true) != false
  def usable?(field, :sort), do: Map.get(field, :sortable?, true) != false
  def usable?(_field, _option), do: true

  @doc "The `PyroManiac.Resource.Expose` of one action, or `nil` when the action is not exposed."

  def exposed(resource, action) do
    if pyro_maniac_resource?(resource) do
      Enum.find(exposed(resource), &(&1.name == action))
    end
  end

  @doc """
  The input of a field in the resource's generated forms
  (`PyroManiac.Resource.Input`, `input :kind, :select`), or nil.
  """
  def input(resource, field) do
    if pyro_maniac_resource?(resource) do
      Enum.find_value(
        Spark.Dsl.Extension.get_entities(resource, [:pyro_maniac]),
        fn
          %PyroManiac.Resource.Input{field: ^field, input: input} -> input
          _ -> nil
        end
      )
    end
  end

  @doc "Whether an action of a resource is exposed."

  def exposed?(resource, action), do: not is_nil(exposed(resource, action))

  @doc "Whether an action of a resource is exposed with `bulk? true`."

  def bulk?(resource, action), do: match?(%{bulk?: true}, exposed(resource, action))

  @doc """
  The names of the generic actions that run an action exposed with `bulk?
  true` over RPC (`PyroManiac.Bulk.Rpc`): `{run, confirm}`.

      iex> PyroManiac.Resource.Info.bulk_rpc_actions(:retire)
      {:pyro_maniac_bulk_retire, :pyro_maniac_bulk_retire_confirm}
  """

  def bulk_rpc_actions(action) do
    {:"pyro_maniac_bulk_#{action}", :"pyro_maniac_bulk_#{action}_confirm"}
  end

  @doc "Whether a read action of a resource is exposed with `aggregate? true`."

  def aggregate?(resource, action), do: match?(%{aggregate?: true}, exposed(resource, action))

  @doc "Whether a read action of a resource is exposed with `export? true`."

  def export?(resource, action), do: match?(%{export?: true}, exposed(resource, action))

  @doc "Whether a create action of a resource is exposed with `import? true`."

  def import?(resource, action), do: match?(%{import?: true}, exposed(resource, action))

  @doc """
  The names of the generic actions of an exposed read action: the
  aggregates of its query (`PyroManiac.Aggregate`) and its export
  (`PyroManiac.Export`): `{aggregate, export}`.

      iex> PyroManiac.Resource.Info.read_rpc_actions(:read)
      {:pyro_maniac_aggregate_read, :pyro_maniac_export_read}
  """

  def read_rpc_actions(action) do
    {:"pyro_maniac_aggregate_#{action}", :"pyro_maniac_export_#{action}"}
  end

  @doc """
  The name of the generic action that imports records with a create action
  exposed with `import? true` (`PyroManiac.Import`).

      iex> PyroManiac.Resource.Info.import_rpc_action(:create)
      :pyro_maniac_import_create
  """

  def import_rpc_action(action), do: :"pyro_maniac_import_#{action}"

  @doc "Whether the resource has a `realtime` section."

  def realtime?(resource) do
    pyro_maniac_resource?(resource) and
      Spark.Dsl.Extension.get_persisted(resource, :pyro_maniac_realtime?, false)
  end

  @doc "The `mode` of the `realtime` section, or `nil` without the section."

  def realtime_mode(resource) do
    if realtime?(resource),
      do: Spark.Dsl.Extension.get_opt(resource, [:pyro_maniac, :realtime], :mode, :validate)
  end

  @doc "The `except` of the `realtime` section."

  def realtime_except(resource) do
    Spark.Dsl.Extension.get_opt(resource, [:pyro_maniac, :realtime], :except, [])
  end

  @doc """
  The `bulk` of the `realtime` section: the bulk actions and the events of
  `PyroManiac.Realtime.broadcast_bulk/3`.
  """

  def realtime_bulk(resource) do
    if realtime?(resource),
      do: Spark.Dsl.Extension.get_opt(resource, [:pyro_maniac, :realtime], :bulk, []),
      else: []
  end

  @doc """
  Whether a publication with a static topic sends the notifications of an
  action. `PyroManiac.SubscriptionManager` subscribes only to static topics.
  """

  def published?(resource, action) do
    resource
    |> Spark.Dsl.Extension.get_entities([:pub_sub])
    |> Enum.filter(&static_topic?/1)
    |> Enum.any?(&covers?(&1, action))
  end

  defp static_topic?(%{topic: topic}), do: topic |> List.wrap() |> Enum.all?(&is_binary/1)
  defp static_topic?(_), do: false

  defp covers?(%Ash.Notifier.PubSub.Publication{action: name}, action) when not is_nil(name),
    do: name == action.name

  defp covers?(%Ash.Notifier.PubSub.Publication{type: type, except: except}, action),
    do: type == action.type and action.name not in List.wrap(except)

  defp covers?(_, _), do: false

  defp pyro_maniac_resource?(resource) when is_atom(resource) do
    Ash.Resource.Info.resource?(resource) and PyroManiac.Resource in Spark.extensions(resource)
  end

  defp pyro_maniac_resource?(_dsl), do: true
end
