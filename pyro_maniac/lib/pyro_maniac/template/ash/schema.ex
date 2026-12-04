defmodule PyroManiac.Template.Ash.Schema do
  @moduledoc """
  What the Ash directives (`PyroManiac.Template.Ash`) know of the
  resources: the resource of an alias, the record type of a resource, the
  kind of a field for a filter, the client names of AshTypescript, and the
  surface (`expose`).
  """

  alias Pyro.Template.Types
  alias PyroManiac.Resource.Info, as: Surface

  @marker :__resource__

  @doc """
  The key of a record type that names its resource, `{:enum, [resource]}`.
  A template never reads it; the directives find a record's resource by it.
  """
  def marker, do: @marker

  # Resources ---------------------------------------------------------------------

  @doc """
  The resource of a source: `module` (the alias as the template's module
  expands it, `Pyro.Template.Syntax.module/2`) when it is an Ash resource.
  `segments` is the alias as written, for the error. Returns `{:ok,
  resource}` or `{:error, message}`.
  """
  def resource(module, segments) do
    written = Enum.join(segments, ".")

    cond do
      resource?(module) ->
        {:ok, module}

      module == Module.concat(segments) ->
        {:error,
         "`#{written}` is not an Ash resource. Alias it in the module (`alias MyApp.Production.#{written}`), or write its module."}

      true ->
        {:error, "`#{written}` is #{inspect(module)}, which is not an Ash resource."}
    end
  end

  @doc "Whether `module` is an Ash resource (it is compiled first)."
  def resource?(module),
    do:
      is_atom(module) and match?({:module, _}, Code.ensure_compiled(module)) and
        Ash.Resource.Info.resource?(module)

  @doc """
  The template type of a record of `resource`: its readable fields
  (`PyroManiac.Types.record_fields/1`), its public relationships `depth`
  levels deep (a `belongs_to` that is never nil is a map, another to-one an
  optional map, a to-many a list), its `label` (`label_field/1`), and the
  marker of its resource.
  """
  def record_type(resource, depth \\ 2) do
    relationships =
      if depth > 0,
        do:
          for(
            rel <- Ash.Resource.Info.public_relationships(resource),
            do: {rel.name, relationship_type(rel, record_type(rel.destination, depth - 1))}
          ),
        else: []

    fields = PyroManiac.Types.record_fields(resource) ++ relationships

    # A read gives `label` as text (nil is ""), also for a nullable field
    # `label` of the resource's own.
    fields =
      if label_field(resource),
        do: List.keystore(fields, :label, 0, {:label, :string}),
        else: fields

    {:map, fields ++ [{@marker, {:enum, [resource]}}]}
  end

  @doc """
  The field that a record's `label` reads: the resource's `default_label`,
  when the resource has no public field `label` of its own; `:label` when
  its own `label` may be nil (the read gives it as text, nil as `""`, so a
  row's `label` is always a string); else nil. A read loads the field and
  gives its text as `label`, which components such as a DataTable take of
  each row.
  """
  def label_field(resource) do
    case Ash.Resource.Info.public_field(resource, :label) do
      nil -> Surface.default_label(resource)
      %{allow_nil?: false} -> nil
      _nullable -> :label
    end
  end

  defp relationship_type(%{cardinality: :many}, inner), do: {:list, inner}
  defp relationship_type(%{allow_nil?: false}, inner), do: inner
  defp relationship_type(_rel, inner), do: {:optional, inner}

  @doc "The resource of a record type, or nil."
  def resource_of(type) do
    case Types.base(type) do
      {:map, fields} ->
        case Keyword.get(fields, @marker) do
          {:enum, [resource]} -> resource
          _ -> nil
        end

      _ ->
        nil
    end
  end

  # Fields ------------------------------------------------------------------------

  @doc """
  The field at a path of names (`[:recipe, :style]`): the relationships, then
  a public attribute, calculation or aggregate. Returns `{:ok, %{field:,
  resource:, relationships: [rel], kind:}}` or `{:error, message}`.
  """
  def field(resource, names), do: field(resource, names, [])

  defp field(resource, [name], rels) do
    found =
      Ash.Resource.Info.public_attribute(resource, name) ||
        Ash.Resource.Info.public_calculation(resource, name) ||
        Ash.Resource.Info.public_aggregate(resource, name)

    case found do
      %{} = f ->
        {:ok,
         %{
           field: f,
           resource: resource,
           relationships: Enum.reverse(rels),
           kind: field_kind(resource, f)
         }}

      _ ->
        if Ash.Resource.Info.public_relationship(resource, name),
          do:
            {:error,
             "`#{name}` is a relationship of #{short(resource)}; compare one of its fields: `#{name}.id`."},
          else:
            {:error,
             "#{short(resource)} has no public field `#{name}`.#{did_you_mean(resource, name)}"}
    end
  end

  defp field(resource, [name | rest], rels) do
    case Ash.Resource.Info.public_relationship(resource, name) do
      %{destination: d} = rel -> field(d, rest, [rel | rels])
      nil -> {:error, "#{short(resource)} has no public relationship `#{name}`."}
    end
  end

  defp did_you_mean(resource, name) do
    names =
      (Ash.Resource.Info.public_attributes(resource) ++
         Ash.Resource.Info.public_calculations(resource) ++
         Ash.Resource.Info.public_aggregates(resource))
      |> Enum.map(&Atom.to_string(&1.name))

    case Enum.max_by(names, &String.jaro_distance(&1, to_string(name)), fn -> nil end) do
      nil ->
        ""

      best ->
        if String.jaro_distance(best, to_string(name)) > 0.8,
          do: " Did you mean `#{best}`?",
          else: ""
    end
  end

  # An aggregate's type is only known through its resource.
  defp field_kind(resource, %Ash.Resource.Aggregate{} = aggregate) do
    case Ash.Resource.Info.aggregate_type(resource, aggregate) do
      {:ok, type} -> kind(type, [])
      _ -> :other
    end
  end

  defp field_kind(_resource, field), do: kind(field)

  @doc "A resource's name without its namespace, for messages."
  def short(resource), do: resource |> Module.split() |> List.last()

  @doc """
  The kind of a field (or an argument) for a filter: `:string`, `:number`,
  `:boolean`, `:date`, `:datetime`, `:time`, `:id`, `{:enum, values}`,
  `{:array, kind}` or `:other`.
  """
  @kinds %{
    Ash.Type.String => :string,
    Ash.Type.CiString => :string,
    Ash.Type.Integer => :number,
    Ash.Type.Float => :number,
    Ash.Type.Decimal => :number,
    Ash.Type.Boolean => :boolean,
    Ash.Type.Date => :date,
    Ash.Type.UtcDatetime => :datetime,
    Ash.Type.UtcDatetimeUsec => :datetime,
    Ash.Type.DateTime => :datetime,
    Ash.Type.NaiveDatetime => :datetime,
    Ash.Type.Time => :time,
    Ash.Type.UUID => :id,
    Ash.Type.UUIDv7 => :id
  }

  def kind(%{type: type, constraints: constraints}), do: kind(type, constraints || [])
  def kind(%{type: type}), do: kind(type, [])

  @doc false
  def kind({:array, inner}, constraints),
    do: {:array, kind(inner, Keyword.get(constraints, :items, []))}

  def kind(type, constraints) do
    type = Ash.Type.get_type(type)

    case Map.fetch(@kinds, type) do
      {:ok, kind} -> kind
      :error -> other_kind(type, constraints)
    end
  end

  defp other_kind(type, constraints) do
    cond do
      type == Ash.Type.Atom and is_list(constraints[:one_of]) ->
        {:enum, constraints[:one_of]}

      not is_atom(type) ->
        :other

      localized = PyroManiac.Localize.kind(type, constraints) ->
        localized

      Code.ensure_loaded?(type) and Ash.Type.NewType.new_type?(type) ->
        kind(Ash.Type.NewType.subtype_of(type), Ash.Type.NewType.constraints(type, constraints))

      function_exported?(type, :values, 0) ->
        {:enum, type.values()}

      true ->
        :other
    end
  end

  @doc "A kind for messages."
  def show({:enum, values}), do: "one of " <> Enum.map_join(values, ", ", &inspect/1)
  def show({:array, k}), do: "a list of #{show(k)}"
  def show(:number), do: "a number"
  def show(:id), do: "an id"
  def show(:other), do: "a value of its own type"
  def show(k), do: "a #{k}"

  @doc """
  Whether a template value of Pyro type `type` (`Pyro.Template.Types`) can be
  compared with a field of `kind`.
  """
  def accepts?(kind, {:optional, t}), do: accepts?(kind, t)
  def accepts?(:number, t), do: t in [:integer, :float, :decimal]
  def accepts?(:string, t), do: t in [:string, :id, :icon] or match?({:enum, _}, t)
  def accepts?(:id, t), do: t in [:id, :string]
  def accepts?(k, t) when k in [:date, :datetime, :time], do: t == :string
  def accepts?(:boolean, t), do: t == :boolean
  def accepts?({:enum, values}, {:enum, vs}), do: Enum.all?(vs, &(&1 in values))
  def accepts?({:enum, _}, :string), do: true
  def accepts?({:array, k}, {:list, t}), do: accepts?(k, t)
  def accepts?(_, _), do: false

  @doc """
  Whether a literal of the query syntax (`{:lit, kind, value, text, pos}`)
  can be compared with a field of `kind`. Returns `:ok` or `{:error,
  message}`.
  """
  def literal(kind, {:lit, lit, value, text, _}) do
    if literal?(kind, lit, value),
      do: :ok,
      else: {:error, "`#{text}` is not #{show(kind)}."}
  end

  defp literal?({:enum, values}, :atom, value), do: value in values
  defp literal?(:number, lit, _value), do: lit in [:integer, :float]
  defp literal?(kind, :string, _value), do: kind in [:string, :id, :date, :datetime, :time]
  defp literal?(kind, :date, _value), do: kind in [:date, :datetime]
  defp literal?(:boolean, :boolean, _value), do: true
  defp literal?(_kind, _lit, _value), do: false

  # Client names --------------------------------------------------------------------

  @doc "The client name of a field or relationship of a resource (AshTypescript)."
  def client(resource, name),
    do: AshTypescript.FieldFormatter.format_field_for_client(name, resource, formatter())

  @doc "A name in the client's format, for names without a resource (operators, inputs)."
  def client_name(name),
    do: AshTypescript.FieldFormatter.format_field_name(to_string(name), formatter())

  defp formatter, do: AshTypescript.Rpc.output_field_formatter()

  @doc "The client path of a field path: the client name of each relationship and of the field."
  def client_path(resource, names) do
    {path, _} =
      Enum.map_reduce(names, resource, fn name, res ->
        next =
          case Ash.Resource.Info.relationship(res, name) do
            %{destination: d} -> d
            nil -> res
          end

        {client(res, name), next}
      end)

    path
  end

  @doc """
  The name of the TypeScript function of an action's RPC action
  (`listBatches`), or nil when the domain has none.
  """
  def rpc_function(resource, action) do
    with true <- Code.ensure_loaded?(PyroManiac.Domain.Typescript.Info),
         name when not is_nil(name) <-
           PyroManiac.Domain.Typescript.Info.rpc_name(resource, action) do
      AshTypescript.Rpc.Codegen.FunctionNames.execution(name)
    else
      _ -> nil
    end
  end

  # The surface ---------------------------------------------------------------------

  @doc "The `expose` of an action, or nil."
  def exposed(resource, action), do: Surface.exposed(resource, action)

  @doc """
  Whether a path of names is in an expanded field list of `expose`
  (`[:name, {:recipe, [:style]}]`). A relationship alone is in it when the
  list has the relationship.
  """
  def in_list?(list, [name]),
    do: Enum.any?(list, &(&1 == name or match?({^name, _}, &1)))

  def in_list?(list, [name | rest]) do
    Enum.any?(list, fn
      {^name, inner} -> in_list?(inner, rest)
      _ -> false
    end)
  end

  @doc """
  The `expose` line that adds a path to an option (`:filter`, `:sort`,
  `:loads`) of an action, for an error's fix.
  """
  def expose_line(action, option, current, names) do
    list = add_path(current, names)
    "expose #{inspect(action)}, #{option}: #{field_list(list)}"
  end

  defp add_path(list, [name]), do: if(in_list?(list, [name]), do: list, else: list ++ [name])

  defp add_path(list, [name | rest]) do
    case Enum.find_index(list, &match?({^name, _}, &1)) do
      nil -> list ++ [{name, add_path([], rest)}]
      i -> List.update_at(list, i, fn {n, inner} -> {n, add_path(inner, rest)} end)
    end
  end

  defp field_list(list) do
    {plain, nested} = Enum.split_with(list, &is_atom/1)

    items =
      Enum.map(plain, &inspect/1) ++
        Enum.map(nested, fn {k, v} -> "#{k}: #{field_list(v)}" end)

    "[" <> Enum.join(items, ", ") <> "]"
  end
end
