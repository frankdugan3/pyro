defmodule PyroManiac.Template.Ash.Check do
  @moduledoc """
  Types the queries of `:pm-read` and `:pm-get` and the links of `:pm-to`
  (`PyroManiac.Template.Ash`) against the resources and their surface.

  A checked query has `resolved`: `%{resource:, action:, rpc:, record:,
  pagination:, input: [{client_name, value}], match: [{client_path,
  value}], waits: [typed]}`. `match` holds the equalities that the source
  adds to the filter (a get's `get_by` fields, a relationship's key);
  a value there may be `{:key_of, typed_record, client_field}`. `waits`
  are the typed values that may be nil: the read waits until they are set.
  Holes are typed in place, and each path of `where` and `sort` gets
  `client` (its client path) and `kind`.
  """

  alias Pyro.Template.{Expr, Types}
  alias PyroManiac.Template.Ash.{Fields, Query, Schema, To}

  @ordered [:<, :<=, :>, :>=]

  # Queries -----------------------------------------------------------------------

  @doc "Checks a query. Returns `{:ok, query}` with `resolved`, or `{:error, errors}`."
  def query(%Query{} = q, env) do
    with {:ok, src} <- source(q, env) do
      ctx = Map.merge(src, %{env: env, waits: src.waits, kind: q.kind})
      {where, ctx, e1} = where(q.where, ctx)
      {sort, ctx, e2} = sort(q.sort, ctx)
      {page, ctx, e3} = page(q.page, ctx)
      e3 = e3 ++ Enum.flat_map(q.load, &load_item(&1, ctx))
      e1 = if e1 == [], do: one_record(q, where, ctx), else: e1

      case e1 ++ e2 ++ e3 do
        [] ->
          resolved =
            Map.take(ctx, [:resource, :action, :rpc, :record, :pagination, :input, :match])

          {:ok,
           %{
             q
             | where: where,
               sort: sort,
               page: page,
               resolved: Map.put(resolved, :waits, Enum.reverse(ctx.waits))
           }}

        errors ->
          {:error, errors}
      end
    end
  end

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  # A get of an action reads at most one record: its `where` sets the primary
  # key or an identity, each field with `==`.
  defp one_record(%Query{kind: :get, source: %{type: :action} = s}, where, ctx) do
    set = MapSet.new(equalities(where))

    if Enum.any?(keys(ctx.resource), &MapSet.subset?(MapSet.new(&1), set)) do
      []
    else
      keys =
        Enum.map_join(
          keys(ctx.resource),
          " or ",
          &Enum.map_join(&1, " and ", fn k -> "`#{k}`" end)
        )

      action = "#{Schema.short(ctx.resource)}.#{ctx.action}"

      [
        err(
          s.at,
          "A `:pm-get` reads one record: its `where` sets the primary key or an identity of #{Schema.short(ctx.resource)} with `==` (#{keys}): `batch <- #{action} where id == {...}`."
        )
      ]
    end
  end

  defp one_record(_q, _where, _ctx), do: []

  defp keys(resource) do
    identities = for %{keys: keys} <- Ash.Resource.Info.identities(resource), do: keys
    [Ash.Resource.Info.primary_key(resource) | identities] ++ has_one_keys(resource)
  end

  # The key of a `belongs_to` whose destination has one record of this
  # resource by it (`Employee has_one :private`, `Private.employee_id`): a
  # get by the parent's key reads that one record.
  defp has_one_keys(resource) do
    for %{type: :belongs_to, source_attribute: key, destination: parent} <-
          Ash.Resource.Info.relationships(resource),
        Enum.any?(Ash.Resource.Info.relationships(parent), fn rel ->
          rel.type == :has_one and rel.destination == resource and
            rel.destination_attribute == key and not Map.get(rel, :no_attributes?, false)
        end),
        do: [key]
  end

  defp equalities({:and, cs}), do: Enum.flat_map(cs, &equalities/1)
  defp equalities({:cmp, :==, %{names: [name]}, _}), do: [name]
  defp equalities(_), do: []

  defp key_path?(%{kind: :get, resource: resource}, [name]),
    do: Enum.any?(keys(resource), &(name in &1))

  defp key_path?(_ctx, _names), do: false

  @doc """
  Checks the generic action of `:pm-call`: an exposed action of type `:action`
  with an RPC action, and its arguments. Returns `{:ok, query}` with
  `resolved`: `%{resource:, action:, rpc:, returns:, constraints:, input:,
  waits:}`, or `{:error, errors}`.
  """
  def call(%Query{source: %{type: :action} = s} = q, env) do
    with {:ok, resource} <- wrap(Schema.resource(s.module, s.alias), s.at),
         {:ok, name} <- action_name(resource, s),
         {:ok, action} <- generic_action(resource, name, s),
         {:ok, _expose, rpc} <- surface(resource, name, s.at),
         {:ok, input, _match, waits} <- args(resource, action, s, env) do
      {:ok,
       %{
         q
         | resolved: %{
             resource: resource,
             action: name,
             rpc: rpc,
             returns: action.returns,
             constraints: action.constraints || [],
             input: input,
             match: [],
             waits: waits
           }
       }}
    end
  end

  defp generic_action(resource, name, s) do
    case Ash.Resource.Info.action(resource, name) do
      %{type: :action, returns: returns} = action when not is_nil(returns) ->
        {:ok, action}

      %{type: :action} ->
        {:error,
         [
           err(
             s.at,
             "`#{name}` of #{Schema.short(resource)} returns nothing; `:pm-call` binds its result."
           )
         ]}

      %{type: type} ->
        {:error,
         [
           err(
             s.at,
             "`#{name}` of #{Schema.short(resource)} is a #{type} action; `:pm-call` runs a generic action (`action :#{name}, :map`)."
           )
         ]}
    end
  end

  # The source: a read action of a resource, or a relationship of a record.
  defp source(%Query{source: %{type: :action} = s}, env) do
    with {:ok, resource} <- wrap(Schema.resource(s.module, s.alias), s.at),
         {:ok, action_name} <- action_name(resource, s),
         {:ok, action} <- read_action(resource, action_name, s),
         {:ok, expose, rpc} <- surface(resource, action_name, s.at),
         {:ok, input, match, waits} <- args(resource, action, s, env) do
      {:ok,
       %{
         resource: resource,
         action: action_name,
         action_struct: action,
         expose: expose,
         rpc: rpc,
         record: Schema.record_type(resource),
         pagination: action.pagination,
         input: input,
         match: match,
         waits: waits
       }}
    end
  end

  defp source(%Query{kind: :get, source: %{type: :relationship} = s}, _env),
    do:
      {:error,
       [
         err(
           s.at,
           "`:pm-get` reads one record of a read action: `batch <- Batch.read where id == {id}`. A record's to-one relationship is a field: `{b.recipe}`."
         )
       ]}

  defp source(%Query{source: %{type: :relationship} = s}, env) do
    with {:ok, %Expr{typed: typed} = e} <- Types.type_expr(s.subject, env) |> wrap_typed(),
         {:ok, resource} <- record_resource(e),
         {:ok, rel} <- relationship(resource, s),
         dest = rel.destination,
         action_name = rel.read_action || primary_read(dest),
         {:ok, action} <- read_action(dest, action_name, s),
         {:ok, expose, rpc} <- surface(dest, action_name, s.at),
         {:ok, match_path} <- match_path(resource, rel, s) do
      key = {:key_of, typed, Schema.client(resource, rel.source_attribute)}

      {:ok,
       %{
         resource: dest,
         action: action_name,
         action_struct: action,
         expose: expose,
         rpc: rpc,
         record: Schema.record_type(dest),
         pagination: action.pagination,
         input: [],
         match: [{match_path, key}],
         waits: [key]
       }}
    end
  end

  # The destination's path that equals the record's key: its attribute
  # (`batch_id` of a has_many), or for a many-to-many a relationship back
  # to the record, through which the destination's read filters: the
  # reverse many-to-many (`tasters.id`) or a has_many to the join resource
  # (`taster_recipes.taster_id`).
  defp match_path(_resource, %{type: :many_to_many} = rel, s) do
    dest = rel.destination

    back =
      Enum.find_value(Ash.Resource.Info.public_relationships(dest), fn
        %{type: :many_to_many, through: through, destination_attribute: attr} = back
        when through == rel.through and attr == rel.source_attribute ->
          [Schema.client(dest, back.name), Schema.client(back.destination, attr)]

        %{type: :has_many, destination: through, destination_attribute: on_join} = back
        when through == rel.through and on_join == rel.destination_attribute_on_join_resource ->
          [
            Schema.client(dest, back.name),
            Schema.client(through, rel.source_attribute_on_join_resource)
          ]

        _ ->
          nil
      end)

    case back do
      nil ->
        {:error,
         [
           err(
             s.at,
             "A read of the many-to-many `#{s.relationship}` filters #{Schema.short(dest)} by a relationship back to the record, and it has none. Add a public `many_to_many` back through #{Schema.short(rel.through)}, or a `has_many` to #{Schema.short(rel.through)}."
           )
         ]}

      path ->
        {:ok, path}
    end
  end

  defp match_path(_resource, rel, _s),
    do: {:ok, [Schema.client(rel.destination, rel.destination_attribute)]}

  @doc """
  The resource of the records that a read gives: its action's, or the
  destination of the record's relationship that it follows
  (`{employee}.addresses`). Returns `{:ok, resource}` or `:error`.
  """
  def records_resource(%Query{} = q, env) do
    case source(q, env) do
      {:ok, %{resource: resource}} -> {:ok, resource}
      _ -> :error
    end
  end

  defp wrap({:ok, v}, _at), do: {:ok, v}
  defp wrap({:error, message}, at), do: {:error, [err(at, message)]}

  defp wrap_typed({:ok, e}), do: {:ok, e}
  defp wrap_typed({:error, e}), do: {:error, [e]}

  defp record_resource(%Expr{typed: typed} = e) do
    case Schema.resource_of(Types.type_of(typed)) do
      nil ->
        {:error,
         [
           err(
             e,
             "`{#{e.source}}` is not a record of a resource, whose relationship a read can follow."
           )
         ]}

      resource ->
        {:ok, resource}
    end
  end

  defp relationship(resource, s) do
    case Ash.Resource.Info.public_relationship(resource, s.relationship) do
      nil ->
        {:error,
         [err(s.at, "#{Schema.short(resource)} has no public relationship `#{s.relationship}`.")]}

      %{cardinality: :one} ->
        {:error,
         [
           err(
             s.at,
             "`#{s.relationship}` is one record, not a list to read; read it as a field: `{b.#{s.relationship}}`."
           )
         ]}

      rel ->
        {:ok, rel}
    end
  end

  defp primary_read(resource) do
    case Ash.Resource.Info.primary_action(resource, :read) do
      %{name: name} -> name
      nil -> :read
    end
  end

  # `Batch.late` names an action of the resource (not a code interface).
  defp action_name(resource, s) do
    if Ash.Resource.Info.action(resource, s.action) do
      {:ok, s.action}
    else
      names = for %{type: :read, name: n} <- Ash.Resource.Info.actions(resource), do: n

      {:error,
       [
         err(
           s.at,
           "#{Schema.short(resource)} has no action #{inspect(s.action)}#{did_you_mean(s.action, names)}"
         )
       ]}
    end
  end

  defp did_you_mean(_name, []), do: "."

  defp did_you_mean(name, names) do
    best = Enum.max_by(names, &String.jaro_distance(to_string(&1), to_string(name)))

    if String.jaro_distance(to_string(best), to_string(name)) > 0.8,
      do: "; did you mean #{inspect(best)}?",
      else: "; its read actions: #{Enum.map_join(names, ", ", &inspect/1)}."
  end

  defp read_action(resource, name, s) do
    case Ash.Resource.Info.action(resource, name) do
      %{type: :read} = action ->
        {:ok, action}

      nil ->
        {:error, [err(s.at, "#{Schema.short(resource)} has no action `#{name}`.")]}

      %{type: type} ->
        {:error,
         [
           err(
             s.at,
             "`#{name}` of #{Schema.short(resource)} is a #{type} action; a read needs a read action."
           )
         ]}
    end
  end

  defp surface(resource, action, at) do
    case Schema.exposed(resource, action) do
      nil ->
        {:error,
         [
           err(
             at,
             "`#{action}` of #{Schema.short(resource)} is not exposed to the browser. Add `expose #{inspect(action)}` to its `pyro_maniac` section."
           )
         ]}

      expose ->
        case Schema.rpc_function(resource, action) do
          nil ->
            {:error,
             [
               err(
                 at,
                 "`#{action}` of #{Schema.short(resource)} has no RPC action. Add `PyroManiac.Domain.Typescript` (`mode :auto`) to its domain, or an `rpc_action` for it."
               )
             ]}

          rpc ->
            {:ok, expose, rpc}
        end
    end
  end

  # The arguments of the action: by name, or in the order that the action
  # declares them.
  defp args(resource, action, s, env) do
    names = Enum.map(action.arguments, & &1.name)

    given =
      s.args
      |> Enum.with_index()
      |> Enum.map(fn {{key, value}, i} -> {key || Enum.at(names, i), value} end)

    where = %{resource: resource, action: action, names: names}

    {input, waits, errors} =
      Enum.reduce(given, {[], [], []}, fn {name, value}, {i, w, e} ->
        case arg(name, value, where, env) do
          {:input, key, v, more} -> {[{key, v} | i], more ++ w, e}
          {:error, errors} -> {i, w, errors ++ e}
        end
      end)

    given_names = Enum.map(given, &elem(&1, 0))
    call = "#{Schema.short(resource)}.#{action.name}"

    missing =
      for %{name: name, allow_nil?: false, default: nil} <- action.arguments,
          name not in given_names,
          do: err(s.at, "`#{call}` needs its argument `#{name}`: `#{call}(#{name}: {...})`.")

    # A misnamed argument is the error; the one it misses follows from it.
    case if(errors == [], do: missing, else: errors) do
      [] -> {:ok, Enum.reverse(input), [], waits}
      errors -> {:error, Enum.reverse(errors)}
    end
  end

  # One argument: `{:input, name, value, waits}` or `{:error, errors}`.
  defp arg(nil, value, w, _env) do
    message =
      "`#{Schema.short(w.resource)}.#{w.action.name}` takes #{length(w.names)} arguments."

    {:error, [err(value_pos(value), message)]}
  end

  defp arg(name, value, w, env) do
    case Enum.find(w.action.arguments, &(&1.name == name)) do
      nil ->
        message = "`#{w.action.name}` of #{Schema.short(w.resource)} has no argument `#{name}`."
        {:error, [err(value_pos(value), message)]}

      argument ->
        tag(:input, Schema.client_name(name), typed_value(value, Schema.kind(argument), env))
    end
  end

  defp tag(kind, key, {:ok, value, waits}), do: {kind, key, value, waits}
  defp tag(_kind, _key, {:error, _} = error), do: error

  defp value_pos({:hole, %Expr{} = e, _}), do: %{line: e.line, column: e.column}
  defp value_pos({:lit, _, _, _, pos}), do: pos
  defp value_pos({:list, _, pos}), do: pos

  # A value for a field or an argument of `kind`: a literal, a list of them, or
  # a hole typed by Pyro. Returns `{:ok, value, waits}` or `{:error, errors}`.
  @doc false
  def typed_value({:hole, %Expr{} = e, pos}, kind, env) do
    case Types.type_expr(e, env) do
      {:ok, %Expr{} = e} -> accept_hole(e, pos, kind)
      {:error, error} -> {:error, [error]}
    end
  end

  def typed_value({:input, which, pos}, kind, _env) do
    if input_kind?(kind),
      do: {:ok, {:input, input_of(which, kind), pos}, []},
      else:
        {:error,
         [
           err(
             pos,
             "`{input}` is the text that the user types, which cannot be compared with #{Schema.show(kind)}. Compare a text, a number, a date or an id with it."
           )
         ]}
  end

  def typed_value({:lit, _, _, _, pos} = lit, kind, _env) do
    case Schema.literal(kind, lit) do
      :ok -> {:ok, lit, []}
      {:error, message} -> {:error, [err(pos, message)]}
    end
  end

  def typed_value({:list, _, pos}, kind, _env),
    do: {:error, [err(pos, "A list goes with `in`; the field is #{Schema.show(kind)}.")]}

  # `{input}` is `{:input, kind, pos}`; a named input `{input.from}` is
  # `{:input, {:from, kind}, pos}`.
  defp input_of({:named, name}, kind), do: {name, input_kind(kind)}
  defp input_of(_text, kind), do: kind

  defp input_kind({:enum, _}), do: :string
  defp input_kind(kind), do: kind

  defp input_kind?({:enum, _}), do: true
  defp input_kind?(kind), do: kind in [:string, :number, :date, :datetime, :time, :id]

  defp accept_hole(%Expr{typed: typed} = e, pos, kind) do
    type = Types.type_of(typed)

    if Schema.accepts?(kind, type) do
      waits = if match?({:optional, _}, type), do: [typed], else: []
      {:ok, {:hole, e, pos}, waits}
    else
      message = "`{#{e.source}}` is #{Types.show(type)}, but the field is #{Schema.show(kind)}."
      {:error, [err(e, message)]}
    end
  end

  # `where` -----------------------------------------------------------------------

  @doc """
  Types a condition of the `where` syntax against `resource` and the
  `expose` of each of `actions` (the reads that it filters): a search's
  `:pm-where`. `{input}` holes are `{:input, kind, pos}` values. Returns
  `{:ok, condition}` or `{:error, errors}`.
  """
  def condition(condition, resource, actions, env) do
    Enum.reduce_while(actions, {:ok, condition}, fn action, {:ok, _} ->
      ctx = %{
        resource: resource,
        action: action,
        expose: Schema.exposed(resource, action),
        env: env,
        waits: []
      }

      case where(condition, ctx) do
        {typed, _ctx, []} -> {:cont, {:ok, typed}}
        {_, _ctx, errors} -> {:halt, {:error, errors}}
      end
    end)
  end

  defp where(nil, ctx), do: {nil, ctx, []}

  defp where({tag, cs}, ctx) when tag in [:and, :or] do
    {cs, {ctx, errors}} =
      Enum.map_reduce(cs, {ctx, []}, fn c, {ctx, errors} ->
        {c, ctx, more} = where(c, ctx)
        {c, {ctx, errors ++ more}}
      end)

    {{tag, cs}, ctx, errors}
  end

  defp where({:not, c}, ctx) do
    {c, ctx, errors} = where(c, ctx)
    {{:not, c}, ctx, errors}
  end

  defp where({:cmp, op, path, value} = c, ctx) do
    with {:ok, path} <- filter_path(path, ctx),
         :ok <- ordered?(op, path),
         {:ok, value, waits} <- cmp_value(op, value, path, ctx.env) do
      {{:cmp, op, path, value}, %{ctx | waits: waits ++ ctx.waits}, []}
    else
      {:error, errors} -> {c, ctx, errors}
    end
  end

  defp where({:in, path, value, negated?} = c, ctx) do
    with {:ok, path} <- filter_path(path, ctx),
         {:ok, value, waits} <- list_value(value, path.kind, ctx.env) do
      {{:in, path, value, negated?}, %{ctx | waits: waits ++ ctx.waits}, []}
    else
      {:error, errors} -> {c, ctx, errors}
    end
  end

  defp where({:call, fun, path, value, pos} = c, ctx) do
    with {:ok, path} <- filter_path(path, ctx),
         {:ok, value, waits} <- call_value(fun, path, value, pos, ctx.env) do
      {{:call, fun, path, value, pos}, %{ctx | waits: waits ++ ctx.waits}, []}
    else
      {:error, errors} -> {c, ctx, errors}
    end
  end

  defp where({:filter, %Expr{} = e, pos} = c, ctx) do
    with {:ok, %Expr{typed: typed} = e} <- Types.type_expr(e, ctx.env),
         :ok <- filter_hole(e, Types.base(Types.type_of(typed)), ctx) do
      {{:filter, e, pos}, ctx, []}
    else
      {:error, error} -> {c, ctx, [error]}
    end
  end

  # A boolean calculation with arguments, in the action's `filter`: each
  # argument is given (unless it may be nil) and typed.
  defp where({:calc, path, args, pos} = c, ctx) do
    with {:ok, path} <- filter_path(path, ctx),
         {:ok, calc} <- calc_with_args(path, ctx),
         {:ok, args, waits} <- calc_args(calc, args, pos, ctx) do
      {{:calc, path, args, pos}, %{ctx | waits: waits ++ ctx.waits}, []}
    else
      {:error, errors} -> {c, ctx, errors}
    end
  end

  defp where({:truthy, path} = c, ctx) do
    case filter_path(path, ctx) do
      {:ok, %{kind: :boolean} = path} ->
        {{:truthy, path}, ctx, []}

      {:ok, path} ->
        {c, ctx,
         [
           err(
             path.at,
             "`#{Query.format_path(path)}` is #{Schema.show(path.kind)}, not a boolean; compare it: `#{Query.format_path(path)} == ...`."
           )
         ]}

      {:error, errors} ->
        {c, ctx, errors}
    end
  end

  defp calc_with_args(%{names: [name]} = path, ctx) do
    case Ash.Resource.Info.public_calculation(ctx.resource, name) do
      %{arguments: [_ | _]} = calc when path.kind == :boolean ->
        {:ok, calc}

      %{arguments: [_ | _]} ->
        {:error,
         [
           err(
             path.at,
             "`#{name}(...)` is a condition, so the calculation gives a boolean; it gives #{Schema.show(path.kind)}."
           )
         ]}

      _ ->
        {:error,
         [
           err(
             path.at,
             "`#{name}(...)` calls a calculation of #{Schema.short(ctx.resource)} with arguments, and `#{name}` is not one."
           )
         ]}
    end
  end

  defp calc_args(calc, args, pos, ctx) do
    names = Enum.map(calc.arguments, & &1.name)

    unknown =
      for {name, _} <- args,
          name not in names,
          do:
            err(
              pos,
              "`#{calc.name}` has no argument `#{name}`; its arguments: #{Enum.map_join(names, ", ", &"`#{&1}`")}."
            )

    missing =
      for %{name: name, allow_nil?: false} <- calc.arguments,
          not Keyword.has_key?(args, name),
          do: err(pos, "`#{calc.name}(...)` needs its argument `#{name}`.")

    typed =
      for {name, value} <- args, arg = Enum.find(calc.arguments, &(&1.name == name)) do
        case typed_value(value, Schema.kind(arg), ctx.env) do
          {:ok, value, waits} -> {:ok, {name, value}, waits}
          {:error, errors} -> {:error, errors}
        end
      end

    case unknown ++ missing ++ Enum.flat_map(typed, &elem_errors/1) do
      [] ->
        {:ok, for({:ok, a, _} <- typed, do: a), Enum.flat_map(typed, fn {:ok, _, w} -> w end)}

      errors ->
        {:error, errors}
    end
  end

  defp elem_errors({:error, errors}), do: errors
  defp elem_errors(_ok), do: []

  # `{f}` alone in `where`: a filter (a map) of the read's resource.
  defp filter_hole(e, {:map, _} = type, ctx) do
    case Schema.resource_of(type) do
      other when other in [nil, ctx.resource] ->
        :ok

      other ->
        {:error,
         err(
           e,
           "`{#{e.source}}` filters #{Schema.short(other)}, but this read is of #{Schema.short(ctx.resource)}. A FilterBar filters the reads of one resource; give this read a FilterBar of its own."
         )}
    end
  end

  defp filter_hole(e, type, ctx),
    do:
      {:error,
       err(
         e,
         "`{#{e.source}}` alone in `where` is a filter of #{Schema.short(ctx.resource)}, such as a FilterBar's value; this is #{Types.show(type)}. Compare a field with it: `field == {#{e.source}}`."
       )}

  # A path of `where`: a public field of the resource, in the action's `filter`.
  defp filter_path(path, ctx) do
    case Schema.field(ctx.resource, path.names) do
      {:ok, info} ->
        if key_path?(ctx, path.names) or Schema.in_list?(ctx.expose.filter, path.names) do
          {:ok,
           Map.merge(path, %{
             client: Schema.client_path(ctx.resource, path.names),
             kind: info.kind
           })}
        else
          {:error,
           [
             err(
               path.at,
               "#{Schema.short(ctx.resource)} does not expose `#{Query.format_path(path)}` to filter `#{ctx.action}`. Add it to the resource: `#{Schema.expose_line(ctx.action, :filter, ctx.expose.filter, path.names)}`."
             )
           ]}
        end

      {:error, message} ->
        {:error, [err(path.at, message)]}
    end
  end

  defp ordered?(op, %{kind: kind} = path) when op in @ordered do
    if kind in [:number, :date, :datetime, :time, :string],
      do: :ok,
      else:
        {:error,
         [
           err(
             path.at,
             "`#{op}` compares numbers, dates and text; `#{Query.format_path(path)}` is #{Schema.show(kind)}. A calculation on the resource can compute what to compare."
           )
         ]}
  end

  defp ordered?(_op, _path), do: :ok

  defp cmp_value(op, {:lit, nil, _, _, pos}, path, _env) do
    if op in [:==, :!=],
      do: {:ok, {:lit, nil, nil, "nil", pos}, []},
      else:
        {:error,
         [err(pos, "`nil` compares with `==` or `!=` (or `is_nil(#{Query.format_path(path)})`).")]}
  end

  # `labels == []`: a list field compares with the empty list (AshTypescript's
  # `eq: []`), which tests that it has no items.
  defp cmp_value(op, {:list, [], _pos} = value, %{kind: {:array, _}}, _env)
       when op in [:==, :!=],
       do: {:ok, value, []}

  defp cmp_value(_op, {:list, [_ | _], pos}, %{kind: {:array, _}} = path, _env),
    do:
      {:error,
       [
         err(
           pos,
           "A list field compares with `[]` only (`#{Query.format_path(path)} == []`); a calculation on the resource can test its items."
         )
       ]}

  defp cmp_value(_op, value, path, env), do: typed_value(value, path.kind, env)

  defp list_value({:input, _, pos}, _kind, _env),
    do: {:error, [err(pos, "`in` takes a list; `{input}` is one text. Compare with `==`.")]}

  defp list_value({:list, items, pos}, kind, env) do
    {items, waits, errors} =
      Enum.reduce(items, {[], [], []}, fn item, {items, waits, errors} ->
        case typed_value(item, kind, env) do
          {:ok, v, more} -> {[v | items], more ++ waits, errors}
          {:error, more} -> {items, waits, errors ++ more}
        end
      end)

    if errors == [], do: {:ok, {:list, Enum.reverse(items), pos}, waits}, else: {:error, errors}
  end

  defp list_value({:hole, %Expr{} = e, pos}, kind, env) do
    case Types.type_expr(e, env) do
      {:ok, %Expr{} = e} -> accept_list(e, pos, kind)
      {:error, error} -> {:error, [error]}
    end
  end

  defp accept_list(%Expr{typed: typed} = e, pos, kind) do
    type = Types.type_of(typed)

    case Types.base(type) do
      {:list, item} when not is_nil(item) ->
        waits = if match?({:optional, _}, type), do: [typed], else: []

        if Schema.accepts?(kind, item),
          do: {:ok, {:hole, e, pos}, waits},
          else:
            {:error,
             [
               err(
                 e,
                 "`{#{e.source}}` is #{Types.show(type)}, but `in` takes a list of #{Schema.show(kind)}."
               )
             ]}

      _ ->
        {:error, [err(e, "`in` takes a list; `{#{e.source}}` is #{Types.show(type)}.")]}
    end
  end

  defp call_value(:is_nil, _path, nil, _pos, _env), do: {:ok, nil, []}

  defp call_value(fun, %{kind: kind} = path, value, pos, env)
       when fun in [:contains, :string_starts_with, :string_ends_with] do
    if kind == :string,
      do: typed_value(value, :string, env),
      else:
        {:error,
         [
           err(
             pos,
             "`#{fun}` takes a text field; `#{Query.format_path(path)}` is #{Schema.show(kind)}."
           )
         ]}
  end

  defp call_value(:has, %{kind: {:array, item}}, value, _pos, env),
    do: typed_value(value, item, env)

  defp call_value(:has, path, _value, pos, _env),
    do:
      {:error,
       [
         err(
           pos,
           "`has` takes a list field; `#{Query.format_path(path)}` is #{Schema.show(path.kind)}."
         )
       ]}

  # `sort` ------------------------------------------------------------------------

  defp sort(items, ctx) do
    {items, {ctx, errors}} =
      Enum.map_reduce(items, {ctx, []}, fn item, {ctx, errors} ->
        case sort_item(item, ctx) do
          {:ok, item} -> {item, {ctx, errors}}
          {:error, more} -> {item, {ctx, errors ++ more}}
        end
      end)

    {items, ctx, errors}
  end

  defp sort_item({:hole, %Expr{} = e, pos}, ctx) do
    with {:ok, %Expr{typed: typed} = e} <- Types.type_expr(e, ctx.env) |> wrap_typed() do
      type = Types.type_of(typed)

      if Types.base(type) in [:string, {:list, :string}, {:list, nil}],
        do: {:ok, {:hole, e, pos}},
        else:
          {:error,
           [
             err(
               e,
               "A sort `{#{e.source}}` is a sort text (`\"-brew_date\"`) or a list of them; this is #{Types.show(type)}."
             )
           ]}
    end
  end

  defp sort_item({:field, %{names: [_]} = path, dir, nils}, ctx) do
    case Schema.field(ctx.resource, path.names) do
      {:ok, info} ->
        if Schema.in_list?(ctx.expose.sort, path.names) do
          {:ok,
           {:field,
            Map.merge(path, %{
              client: Schema.client_path(ctx.resource, path.names),
              kind: info.kind
            }), dir, nils}}
        else
          {:error,
           [
             err(
               path.at,
               "#{Schema.short(ctx.resource)} does not expose `#{Query.format_path(path)}` to sort `#{ctx.action}`. Add it to the resource: `#{Schema.expose_line(ctx.action, :sort, ctx.expose.sort, path.names)}`."
             )
           ]}
        end

      {:error, message} ->
        {:error, [err(path.at, message)]}
    end
  end

  defp sort_item({:field, path, _, _}, _ctx),
    do:
      {:error,
       [
         err(
           path.at,
           "A read sorts by the resource's own fields; `#{Query.format_path(path)}` is a path. A calculation on the resource can bring it in."
         )
       ]}

  # `page` ------------------------------------------------------------------------

  # A path of `load`: a field of the resource, through relationships and
  # embedded records, which the action's `expose` loads.
  defp load_item(path, ctx) do
    cond do
      not loadable?(ctx.resource, path.names) ->
        [
          err(
            path.at,
            "#{Schema.short(ctx.resource)} has no public field `#{Query.format_path(path)}` to load."
          )
        ]

      Fields.not_exposed(ctx.resource, ctx.expose.loads, [path.names]) != [] ->
        [
          err(
            path.at,
            "#{Schema.short(ctx.resource)} does not expose `#{Query.format_path(path)}` to load in `#{ctx.action}`. Add it to the resource: `#{Schema.expose_line(ctx.action, :loads, ctx.expose.loads, path.names)}`."
          )
        ]

      true ->
        []
    end
  end

  defp loadable?(resource, [name | rest]) do
    case Ash.Resource.Info.public_relationship(resource, name) do
      %{destination: dest} ->
        rest == [] or loadable?(dest, rest)

      nil ->
        case Fields.embedded_resource(resource, name) do
          nil -> rest == [] and Fields.public_field?(resource, name)
          embedded -> rest == [] or loadable?(embedded, rest)
        end
    end
  end

  defp page(nil, ctx), do: {nil, ctx, []}

  # `limit` is sent as a page, so the action paginates: a read that fetched
  # every row to show the first few would read the whole table.
  defp page({kind, _, pos} = page, %{pagination: p} = ctx) when p in [nil, false] do
    word =
      case kind do
        :hole -> "page {...}"
        :limit -> "limit"
        :size -> "page"
      end

    {page, ctx,
     [
       err(
         pos,
         "`#{ctx.action}` of #{Schema.short(ctx.resource)} has no pagination, so it takes no `#{word}`. Add `pagination offset?: true, required?: false` to the action."
       )
     ]}
  end

  defp page({:limit, _, _} = page, ctx), do: {page, ctx, []}

  defp page({:hole, %Expr{} = e, pos} = page, ctx) do
    case Types.type_expr(e, ctx.env) do
      {:ok, %Expr{} = e} ->
        case page_hole(e) do
          :ok -> {{:hole, e, pos}, ctx, []}
          {:error, message} -> {page, ctx, [err(e, message)]}
        end

      {:error, error} ->
        {page, ctx, [error]}
    end
  end

  defp page({:size, _, _} = page, ctx), do: {page, ctx, []}

  defp page_hole(%Expr{typed: typed, source: source}) do
    case Types.base(Types.type_of(typed)) do
      {:map, fields} when is_list(fields) ->
        if Keyword.has_key?(fields, :limit) or Keyword.has_key?(fields, :size),
          do: :ok,
          else:
            {:error,
             "A page `{#{source}}` has a `size` (and a `page`), or a `limit` (and an `offset`)."}

      type ->
        {:error,
         "A page `{#{source}}` is a Pagination's value, a map with a `size` and a `page`; this is #{Types.show(type)}."}
    end
  end

  # Links -------------------------------------------------------------------------

  @doc """
  Checks a link: its target is compiled and has a route (`route/0`), every
  route param is given and typed, and `with` is `and` of conditions on
  `name.field`. Returns `{:ok, to}` with `resolved: %{module:, route:,
  params:, with: [{name, condition}]}` or `{:error, errors}`.

  A target that waits on this module to compile (two pages that link to
  each other) is not available yet: `route` is then nil, and the lowering
  checks the target (`target/1`, `with_target/3`) once every module is
  compiled.

  `with` is checked against the target's template (`with_target/3`).
  """
  def to(%To{} = to, env) do
    module = to.module || Module.concat(to.target)
    {params, errors} = Enum.reduce(to.params, {[], []}, &route_param(&1, &2, env))
    {with, with_errors} = with_values(to.with, env)

    # Checked once: a second `Code.ensure_compiled/1` may answer differently
    # while the parallel compiler resolves a cycle.
    route =
      case Code.ensure_compiled(module) do
        {:error, :unavailable} -> {:ok, nil}
        compiled -> target(%{to | module: module}, compiled)
      end

    target_errors = if with_errors == [], do: target_errors(route, module, with, env), else: []

    case {route, errors ++ with_errors ++ target_errors} do
      {{:ok, route}, []} ->
        {:ok,
         %{
           to
           | module: module,
             resolved: %{module: module, route: route, params: Enum.reverse(params), with: with}
         }}

      {{:ok, _}, errors} ->
        {:error, errors}

      {{:error, more}, errors} ->
        {:error, more ++ errors}
    end
  end

  defp target_errors({:ok, route}, module, with, env) when is_binary(route) do
    case with_target(module, with, env) do
      :ok -> []
      {:error, errors} -> errors
    end
  end

  defp target_errors(_route, _module, _with, _env), do: []

  @doc """
  Checks a link's target: a compiled module with a route (`route/0`) whose
  params are those that the link gives. Returns `{:ok, route}` or
  `{:error, errors}`.
  """
  def target(%To{} = to) do
    module = to.module || Module.concat(to.target)
    target(to, Code.ensure_compiled(module))
  end

  @doc """
  Checks a link's `with` (`[{as, {:eq | :in, path, value}}]`) against the
  template of its compiled target `module`: each `as` is the `:pm-bind` name of
  a FilterBar there, and each field one that the reads which take the
  filter may filter by (`expose`). The values are typed in `env`; with a
  nil `env` (a target checked at the lowering) only the names and the
  fields are. A target that is not a component (a module with `route/0`)
  is not checked. Returns `:ok` or `{:error, errors}`.
  """
  def with_target(_module, [], _env), do: :ok

  def with_target(module, with, env) do
    case target_ir(module) do
      nil ->
        :ok

      ir ->
        names = PyroManiac.Template.Ash.Lists.as_names(ir)

        case Enum.flat_map(with, &with_condition(&1, names, module, env)) do
          [] -> :ok
          errors -> {:error, errors}
        end
    end
  end

  defp target_ir(module) do
    if exports?(module, :spark_dsl_config, 0), do: Pyro.Component.Info.ir(module)
  rescue
    _ -> nil
  end

  defp with_condition({as, {op, path, value}}, names, module, env) do
    written = Schema.short(module)

    case Map.get(names, as) do
      nil ->
        [err(path.at, "#{written} #{as_list(names)}; `#{as}` is not one.")]

      {:filter, reads} ->
        Enum.flat_map(reads, &with_read(&1, with_check(op, path, value, env), env))

      {kind, _reads} ->
        [
          err(
            path.at,
            "`#{as}` of #{written} is #{as_kind(kind)}; a link's `with` sets the filter of a FilterBar (its `:pm-bind` name)."
          )
        ]
    end
  end

  defp with_read({resource, action}, check, env) do
    case condition(check, resource, [action], env || %{}) do
      {:ok, _} -> []
      {:error, errors} -> errors
    end
  end

  defp as_list(names) when map_size(names) == 0,
    do: "has no component with `:pm-bind`, so a link's `with` has nothing to set"

  defp as_list(names),
    do:
      "names its components' values with `:pm-bind`: " <>
        Enum.map_join(Enum.sort(Map.keys(names)), ", ", &"`#{&1}`")

  defp as_kind(:page), do: "a page (a Pagination)"
  defp as_kind(:table), do: "a table's sort and columns"
  defp as_kind(_), do: "not a filter"

  # The condition that `with` sets, as `where` writes it; without an
  # environment its value is left out (nil, or an empty list).
  defp with_check(:eq, path, _value, nil), do: {:cmp, :==, path, {:lit, nil, nil, "nil", path.at}}
  defp with_check(:in, path, _value, nil), do: {:in, path, {:list, [], path.at}, false}
  defp with_check(:eq, path, value, _env), do: {:cmp, :==, path, value}
  defp with_check(:in, path, value, _env), do: {:in, path, value, false}

  @doc """
  Whether a compiled `module` exports `name/arity`. A module that the
  parallel compiler has compiled but not written is loaded only when a
  function of it is called (`function_exported?/3` would say no), so this
  asks the module.
  """
  def exports?(module, name, arity) do
    {name, arity} in module.__info__(:functions)
  rescue
    UndefinedFunctionError -> false
  end

  defp target(%To{} = to, compiled) do
    module = to.module || Module.concat(to.target)
    written = Enum.join(to.target, ".")

    cond do
      not match?({:module, _}, compiled) ->
        {:error,
         [
           err(
             to.at,
             "`#{written}` is not a module. Alias it in the module (`alias MyAppWeb.#{written}`), or write its module."
           )
         ]}

      not exports?(module, :route, 0) ->
        {:error, [err(to.at, "#{written} has no route (`route/0`), so a link cannot open it.")]}

      true ->
        route_params(to, module.route(), written)
    end
  end

  defp route_params(to, route, written) do
    route_params =
      Regex.scan(~r/:([a-z_][a-z0-9_]*)/, route) |> Enum.map(&String.to_atom(List.last(&1)))

    given = Enum.map(to.params, &elem(&1, 0))

    unknown =
      for {name, value} <- to.params,
          name not in route_params,
          do:
            err(value_pos(value), "The route of #{written}, `#{route}`, has no param `#{name}`.")

    missing =
      for name <- route_params,
          name not in given,
          do:
            err(
              to.at,
              "The route of #{written}, `#{route}`, needs `#{name}`: `#{written}(#{name}: {...})`."
            )

    case unknown ++ missing do
      [] -> {:ok, route}
      errors -> {:error, errors}
    end
  end

  defp route_param({name, value}, {params, errors}, env) do
    case typed_value(value, :string, env) do
      {:ok, v, _} -> {[{name, v} | params], errors}
      {:error, more} -> {params, errors ++ more}
    end
  end

  # `with` writes the target's values in its URL, as a FilterBar keeps its
  # filter there (`?f[batch_id]=...`): a field is equal to a value, or in a
  # list of values, joined by `and`.
  defp with_values(nil, _env), do: {[], []}

  defp with_values(condition, env) do
    conditions = flatten_and(condition)

    Enum.reduce(conditions, {[], []}, fn
      {:cmp, :==, %{names: [_, _]} = p, {:lit, nil, _, _, pos}}, {acc, errors} ->
        {acc,
         errors ++
           [
             err(
               pos,
               "A link's `with` cannot set `#{Query.format_path(p)}` to nil: a URL has no nil. Leave the condition out."
             )
           ]}

      {:cmp, :==, %{names: [as, field]} = p, value}, {acc, errors} ->
        case with_value(value, env) do
          {:ok, v} -> {acc ++ [{as, {:eq, %{p | names: [field]}, v}}], errors}
          {:error, more} -> {acc, errors ++ more}
        end

      {:in, %{names: [as, field]} = p, value, false}, {acc, errors} ->
        case with_value(value, env) do
          {:ok, v} -> {acc ++ [{as, {:in, %{p | names: [field]}, v}}], errors}
          {:error, more} -> {acc, errors ++ more}
        end

      other, {acc, errors} ->
        {acc, errors ++ [err(condition_pos(other), with_error(other))]}
    end)
  end

  @with_form "`f.field == {value}` or `f.field in [...]` (`f` the `:pm-bind` name of the target's component), joined by `and`"

  defp with_error({:cmp, _, %{names: [_, _, _ | _] = names}, _}), do: path_error(names)
  defp with_error({:in, %{names: [_, _, _ | _] = names}, _, _}), do: path_error(names)

  defp with_error({:cmp, _, %{names: [_, _]} = p, _} = c),
    do:
      "A link's `with` writes the target's values in its URL, which has only #{@with_form}; `#{Query.format_path(p)} #{cmp_op(c)} ...` is not one. Filter the target's read itself, or give the target a search for it."

  defp with_error({:in, %{names: [_, _]}, _, true}),
    do:
      "A link's `with` writes the target's values in its URL, which has only #{@with_form}; `not in` is not one."

  defp with_error(_condition),
    do: "A link's `with` sets the target's values: #{@with_form}."

  defp path_error(names),
    do:
      "A link's `with` sets one field of a value of the target, `f.field`; `#{Enum.join(names, ".")}` is a path. Use the field of the key, such as `f.recipe_id`."

  defp cmp_op({:cmp, op, _, _}), do: Atom.to_string(op)

  defp flatten_and({:and, cs}), do: Enum.flat_map(cs, &flatten_and/1)
  defp flatten_and(c), do: [c]

  defp condition_pos({:cmp, _, p, _}), do: p.at
  defp condition_pos({:in, p, _, _}), do: p.at
  defp condition_pos({:truthy, p}), do: p.at
  defp condition_pos({:calc, _, _, pos}), do: pos
  defp condition_pos({:call, _, _, _, pos}), do: pos
  defp condition_pos({:filter, _, pos}), do: pos
  defp condition_pos({:not, c}), do: condition_pos(c)
  defp condition_pos({_tag, [c | _]}), do: condition_pos(c)

  defp with_value({:hole, %Expr{} = e, pos}, env) do
    case Types.type_expr(e, env) do
      {:ok, e} -> {:ok, {:hole, e, pos}}
      {:error, error} -> {:error, [error]}
    end
  end

  defp with_value({:list, items, pos}, env) do
    results = Enum.map(items, &with_value(&1, env))

    case for({:error, e} <- results, do: e) |> List.flatten() do
      [] -> {:ok, {:list, for({:ok, v} <- results, do: v), pos}}
      errors -> {:error, errors}
    end
  end

  defp with_value(lit, _env), do: {:ok, lit}
end
