defmodule PyroManiac.Template.Ash.Actions do
  @moduledoc """
  Checks the action directives of `PyroManiac.Template.Ash`: `:pm-run`,
  `:pm-if-can`, `:pm-confirm`, `:pm-draft`, `:pm-run-form`, `:pm-form`, `:pm-field` on an
  input and `:pm-inline-edit` on a column.

  Each resolves an action call against the resource and its surface
  (`expose`):

    * `advance(b)`, `update(b)`, `destroy(b)`: an update, a destroy or a
      generic action of the record's resource;
    * `create(Batch)`, `create(QualityTest, batch_id: b.id)`: an action of
      the resource, with fixed inputs;
    * `bulk(advance, table.selection)`: the action over a DataTable's
      selection (`expose ..., bulk?: true`);
    * `clone(b)`: the primary create of the record's resource, its form
      filled with the record's values.

  A checked call is a `PyroManiac.Template.Ash.Actions.Call`.
  """

  alias Pyro.Template.{Attr, Component, Directive, Element, Expr, Extension, SlotEntry, Types}
  alias PyroManiac.Template.Ash.{Boards, Check, Lists, Query, Schema}

  @marker :__resource__
  @form :__form__
  @reads :__reads__
  # A row of a managed argument (`:pm-each-input`): the attribute that the parent
  # fills (`shipment_id`), left out of the row's inputs.
  @rows :__rows__

  defmodule Call do
    @moduledoc """
    A checked action call. `kind` is `:create`, `:update`, `:destroy`,
    `:action` or `:bulk`; `record` the typed record (nil for a call on the
    resource); `input` the fixed inputs `[{client_name, typed}]`; `fields`
    the inputs of its form (`PyroManiac.Template.Ash.Actions.fields/3`);
    `read` the RPC function that loads an update's record; `version` the
    client name of the version (`conflicts`); `selection` and `table` the
    `:pm-bind` name of a bulk call's DataTable and its read action; `clone` is
    true for `clone(b)`, a create whose form starts with the record's
    values.
    """
    defstruct [
      :fun,
      :kind,
      :resource,
      :action,
      :rpc,
      :record,
      :read,
      :version,
      :table,
      :read_action,
      :title,
      clone: false,
      input: [],
      fields: []
    ]
  end

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  # Calls ---------------------------------------------------------------------------

  @doc """
  Checks an action call. Returns `{:ok, %Call{}}` or `{:error, errors}`.
  `what` names the directive in messages (`:pm-run`).
  """
  def call(%Expr{quoted: {:bulk, _, [action, selection]}} = e, env, _what),
    do: bulk(e, action, selection, env)

  def call(%Expr{quoted: {fun, _, [subject | rest]}} = e, env, what)
      when is_atom(fun) and fun not in [:., :<-, :__aliases__] do
    with {:ok, fixed} <- fixed(rest, e, what),
         {:ok, resource, record} <- subject(subject, e, env) do
      if clone?(fun, resource, record),
        do: clone(resource, record, fixed, e, env),
        else: action_call(fun, resource, record, fixed, e, env)
    end
  end

  def call(%Expr{} = e, _env, what),
    do:
      {:error,
       [
         err(
           e,
           "`#{what}` takes an action call: `advance(b)`, `create(Batch)`, `create(QualityTest, batch_id: b.id)` or `bulk(advance, table.selection)`."
         )
       ]}

  defp action_call(fun, resource, record, fixed, e, env) do
    with {:ok, action} <- action(resource, fun, record, e),
         {:ok, rpc} <- surface(resource, fun, e),
         {:ok, input} <- input(resource, action, fixed, e, env) do
      {:ok,
       %Call{
         fun: fun,
         kind: kind(action),
         resource: resource,
         action: action,
         rpc: rpc,
         record: record,
         input: input,
         fields: fields(resource, action, Keyword.keys(fixed)),
         read: if(action.type == :update, do: read_rpc(resource)),
         version: version(resource, action),
         title: title(resource, action)
       }}
    end
  end

  # `clone(b)`, unless the resource has an action named `clone`.
  defp clone?(:clone, resource, record),
    do: record != nil and Ash.Resource.Info.action(resource, :clone) == nil

  defp clone?(_fun, _resource, _record), do: false

  defp clone(resource, record, fixed, e, env) do
    short = Schema.short(resource)

    with {:ok, action} <- primary_create(resource, e),
         {:ok, rpc} <- surface(resource, action.name, e),
         {:ok, input} <- input(resource, action, fixed, e, env),
         {:ok, read} <- clone_read(resource, e) do
      {:ok,
       %Call{
         fun: action.name,
         kind: :create,
         clone: true,
         resource: resource,
         action: action,
         rpc: rpc,
         record: record,
         input: input,
         fields: fields(resource, action, Keyword.keys(fixed)),
         read: read,
         title: title(resource, action)
       }}
    else
      {:error, [%{message: m} = error]} when is_binary(m) ->
        {:error, [%{error | message: "`clone` of #{short}: " <> m}]}

      other ->
        other
    end
  end

  defp primary_create(resource, e) do
    case Ash.Resource.Info.primary_action(resource, :create) do
      nil ->
        {:error, [err(e, "#{Schema.short(resource)} has no primary create, which `clone` runs.")]}

      action ->
        {:ok, action}
    end
  end

  defp clone_read(resource, e) do
    case read_rpc(resource) do
      nil ->
        {:error,
         [
           err(
             e,
             "its primary read, which loads the record's values, is not exposed. Add `expose :read` to its `pyro_maniac` section."
           )
         ]}

      rpc ->
        {:ok, rpc}
    end
  end

  defp fixed([], _e, _what), do: {:ok, []}

  defp fixed([kw], e, what) when is_list(kw) do
    if Keyword.keyword?(kw),
      do: {:ok, kw},
      else: fixed([nil, nil], e, what)
  end

  defp fixed(_rest, e, what),
    do:
      {:error,
       [
         err(
           e,
           "`#{what}` takes the record or the resource, then the fixed inputs: `create(QualityTest, batch_id: b.id)`."
         )
       ]}

  defp subject(module, e, _env) when is_atom(module) and module not in [nil, true, false] do
    if Schema.resource?(module),
      do: {:ok, module, nil},
      else: {:error, [err(e, "`#{inspect(module)}` is not an Ash resource.")]}
  end

  defp subject(quoted, e, env) do
    case Types.type_expr(sub(e, quoted), env) do
      {:ok, %Expr{typed: typed} = typed_e} ->
        case Schema.resource_of(Types.type_of(typed)) do
          nil ->
            {:error,
             [
               err(
                 e,
                 "`#{typed_e.source}` is not a record of a resource. An action runs on a record (`advance(b)`) or on a resource (`create(Batch)`)."
               )
             ]}

          resource ->
            {:ok, resource, typed}
        end

      {:error, error} ->
        {:error, [error]}
    end
  end

  defp sub(%Expr{} = e, quoted),
    do: %Expr{quoted: quoted, source: Macro.to_string(quoted), line: e.line, column: e.column}

  defp action(resource, fun, record, e) do
    short = Schema.short(resource)

    case Ash.Resource.Info.action(resource, fun) do
      nil ->
        names =
          for %{type: t, name: n} <- Ash.Resource.Info.actions(resource), t != :read, do: n

        {:error, [err(e, "#{short} has no action #{inspect(fun)}#{did_you_mean(fun, names)}")]}

      %{type: :read} ->
        {:error,
         [
           err(
             e,
             "`#{fun}` of #{short} is a read; an action runs a create, an update, a destroy or a generic action."
           )
         ]}

      %{type: :create} when record != nil ->
        {:error, [err(e, "`#{fun}` creates a record: name its resource, `#{fun}(#{short})`.")]}

      %{type: type} when type in [:update, :destroy] and record == nil ->
        {:error,
         [err(e, "`#{fun}` changes a record of #{short}: give it the record, `#{fun}(record)`.")]}

      %{type: :action} when record != nil ->
        {:error,
         [
           err(
             e,
             "`#{fun}` is a generic action of #{short}: name the resource, `#{fun}(#{short})`."
           )
         ]}

      action ->
        {:ok, action}
    end
  end

  defp did_you_mean(_name, []), do: "."

  defp did_you_mean(name, names) do
    best = Enum.max_by(names, &String.jaro_distance(to_string(&1), to_string(name)))

    if String.jaro_distance(to_string(best), to_string(name)) > 0.8,
      do: "; did you mean #{inspect(best)}?",
      else: "; its actions: #{Enum.map_join(names, ", ", &inspect/1)}."
  end

  defp surface(resource, name, e) do
    short = Schema.short(resource)
    rpc = Schema.rpc_function(resource, name)

    cond do
      Schema.exposed(resource, name) == nil ->
        {:error,
         [
           err(
             e,
             "`#{name}` of #{short} is not exposed to the browser. Add `expose #{inspect(name)}` to its `pyro_maniac` section."
           )
         ]}

      rpc == nil ->
        {:error,
         [
           err(
             e,
             "`#{name}` of #{short} has no RPC action. Add `PyroManiac.Domain.Typescript` (`mode :auto`) to its domain, or an `rpc_action` for it."
           )
         ]}

      true ->
        {:ok, rpc}
    end
  end

  defp kind(%{type: type}) when type in [:create, :update, :destroy], do: type
  defp kind(_action), do: :action

  # The fixed inputs: accepted attributes or arguments, typed by the field.
  defp input(resource, action, fixed, e, env) do
    {input, errors} =
      Enum.reduce(fixed, {[], []}, fn {name, quoted}, {input, errors} ->
        case fixed_input(resource, action, name, sub(e, quoted), env) do
          {:ok, pair} -> {input ++ [pair], errors}
          {:error, error} -> {input, errors ++ [error]}
        end
      end)

    if errors == [], do: {:ok, input}, else: {:error, errors}
  end

  defp fixed_input(resource, action, name, e, env) do
    with {:ok, field, client} <- input_field(resource, action, name, e),
         {:ok, typed} <- typed_input(e, field, env) do
      {:ok, {client, typed}}
    end
  end

  defp input_field(resource, action, name, e) do
    case input_field(resource, action, name) do
      nil ->
        {:error,
         err(e, "`#{action.name}` of #{Schema.short(resource)} takes no input `#{name}`.")}

      {field, client} ->
        {:ok, field, client}
    end
  end

  defp input_field(resource, action, name) do
    argument = Enum.find(action.arguments, &(&1.name == name and &1.public?))

    cond do
      argument ->
        {argument, Schema.client_name(name)}

      name in (Map.get(action, :accept) || []) ->
        {Ash.Resource.Info.attribute(resource, name), Schema.client(resource, name)}

      true ->
        nil
    end
  end

  defp typed_input(%Expr{} = e, field, env) do
    with {:ok, %Expr{typed: typed}} <- Types.type_expr(e, env) do
      kind = Schema.kind(field)
      type = Types.type_of(typed)

      if kind == :other or Schema.accepts?(kind, type),
        do: {:ok, typed},
        else:
          {:error,
           err(
             e,
             "`#{e.source}` is #{Types.show(type)}, but `#{field.name}` is #{Schema.show(kind)}."
           )}
    end
  end

  # `bulk(advance, table.selection)`: the selection of a DataTable with
  # `:pm-bind` and `:pm-selectable`, whose type names the resource of its read.
  defp bulk(e, action, selection, env) do
    with {:ok, fun} <- bulk_action(action, e),
         {:ok, table, resource, read_action} <- bulk_table(selection, e, env),
         {:ok, act} <- bulk_target(resource, fun, e),
         {:ok, rpc} <- bulk_rpc(resource, fun, e) do
      {:ok,
       %Call{
         fun: fun,
         kind: :bulk,
         resource: resource,
         action: act,
         rpc: rpc,
         table: table,
         read_action: read_action,
         fields: [],
         title: title(resource, act)
       }}
    end
  end

  defp bulk_action({name, _, ctx}, _e) when is_atom(name) and is_atom(ctx), do: {:ok, name}
  defp bulk_action(name, _e) when is_atom(name), do: {:ok, name}

  defp bulk_action(_, e),
    do: {:error, [err(e, "`bulk` names the action first: `bulk(advance, table.selection)`.")]}

  defp bulk_table({{:., _, [{table, _, ctx}, :selection]}, _, _}, e, env)
       when is_atom(table) and is_atom(ctx) do
    with %Expr{} = te <- sub(e, {table, [line: e.line, column: e.column], nil}),
         {:ok, %Expr{typed: typed}} <- Types.type_expr(te, env),
         {:map, fields} <- Types.base(Types.type_of(typed)),
         true <- Keyword.has_key?(fields, :selection),
         {:enum, [resource]} <- Keyword.get(fields, @marker),
         {:enum, [read_action]} <- Keyword.get(fields, @reads) do
      {:ok, table, resource, read_action}
    else
      {:error, error} when is_map(error) ->
        {:error, [error]}

      _ ->
        {:error,
         [
           err(
             e,
             "`bulk` runs on the selection of a DataTable with `:pm-bind`, `:pm-selectable` and a `:pm-read`: `bulk(advance, #{table}.selection)`."
           )
         ]}
    end
  end

  defp bulk_table(_selection, e, _env),
    do:
      {:error,
       [
         err(
           e,
           "`bulk` runs on the selection of a DataTable with `:pm-bind` and `:pm-selectable`: `bulk(advance, table.selection)`."
         )
       ]}

  defp bulk_target(resource, fun, e) do
    case Ash.Resource.Info.action(resource, fun) do
      %{type: type} = action when type in [:update, :destroy] ->
        {:ok, action}

      _ ->
        {:error,
         [
           err(
             e,
             "`bulk` runs an update or a destroy of #{Schema.short(resource)}; it has no such action #{inspect(fun)}."
           )
         ]}
    end
  end

  defp bulk_rpc(resource, fun, e) do
    {run, _confirm} = PyroManiac.Resource.Info.bulk_rpc_actions(fun)

    case Schema.exposed(resource, fun) do
      %{bulk?: true} ->
        case Schema.rpc_function(resource, run) do
          nil ->
            {:error,
             [
               err(
                 e,
                 "`#{fun}` of #{Schema.short(resource)} has no bulk RPC action. Add `PyroManiac.Domain.Typescript` (`mode :auto`) to its domain."
               )
             ]}

          rpc ->
            {:ok, rpc}
        end

      _ ->
        {:error,
         [
           err(
             e,
             "`#{fun}` of #{Schema.short(resource)} is not exposed in bulk. Add `expose #{inspect(fun)}, bulk?: true` to its `pyro_maniac` section."
           )
         ]}
    end
  end

  @doc "The RPC function of the exposed primary read of `resource` (an update's record), or nil."
  def read_rpc(resource) do
    with %{name: read} <- Ash.Resource.Info.primary_action(resource, :read),
         %{} <- Schema.exposed(resource, read) do
      Schema.rpc_function(resource, read)
    else
      _ -> nil
    end
  end

  @doc """
  The client name of the version attribute that the update `action`
  checks (`conflicts`, its argument `expected_version`), or nil.
  """
  def version(resource, %{type: :update} = action) do
    with version when not is_nil(version) <-
           PyroManiac.Resource.Info.version_attribute(resource),
         true <- Enum.any?(action.arguments, &(&1.name == :expected_version)) do
      Schema.client(resource, version)
    else
      _ -> nil
    end
  end

  def version(_resource, _action), do: nil

  defp title(resource, %{type: :create, name: :create}),
    do: "New " <> String.downcase(Lists.humanize(underscore(resource)))

  defp title(resource, %{type: :update, name: :update}),
    do: "Edit " <> String.downcase(Lists.humanize(underscore(resource)))

  defp title(_resource, %{name: name}), do: Lists.humanize(name)

  defp underscore(resource),
    do: resource |> Schema.short() |> Macro.underscore() |> String.to_atom()

  # Fields --------------------------------------------------------------------------

  @doc """
  The inputs of an action's form: each public accepted attribute and public
  argument (but `expected_version` and the `fixed` names), as a field spec
  of `pyro-maniac-solid` (`FieldSpec`): `%{"client" => ..., "name" => ...,
  "kind" => ..., "label" => ..., "required" => ..., "options" => ...,
  "relation" => ..., "input" => ...}`, `input` the resource's input of
  the field (`PyroManiac.Resource.Input`). A field of a type that no input edits is left out.
  An argument that a `manage_relationship` change takes (`argument :lines,
  {:array, :map}`) is a field of kind `rows`, whose `rows` are the inputs
  of the related resource's primary create, without the attribute that the
  relationship fills. Its rows go to the server as `manage_relationship`
  expects them, as an AshPhoenix form of the action sends them
  (`manage/3`): `load` when an update's form reads the record's rows, and
  `match`, what an existing row sends besides its key.
  """
  def fields(resource, action, fixed \\ []) do
    attributes =
      for name <- Map.get(action, :accept) || [],
          name not in fixed,
          %{public?: true} = attribute <- [Ash.Resource.Info.attribute(resource, name)],
          do: {attribute, Schema.client(resource, name)}

    arguments =
      for %{public?: true} = argument <- action.arguments,
          argument.name not in [:expected_version | fixed],
          do: {argument, Schema.client_name(argument.name)}

    for {field, client} <- attributes ++ arguments,
        spec = spec(resource, action, field, client),
        spec != nil,
        do: spec
  end

  defp spec(resource, action, field, client) do
    case managed(resource, action, field.name) do
      %{} = rel -> rows_spec(resource, action, rel, field, client)
      nil -> plain_spec(resource, action, field, client)
    end
  end

  defp rows_spec(resource, action, rel, field, client) do
    case row_action(rel) do
      nil ->
        nil

      create ->
        rows =
          for spec <- fields(rel.destination, create, [rel.destination_attribute]),
              into: %{},
              do: {spec["client"], Map.delete(spec, "client")}

        manage = manage(resource, action, field.name)

        %{
          "client" => client,
          "name" => Atom.to_string(field.name),
          "kind" => "rows",
          "label" => label(field.name),
          "required" => false,
          "rows" => rows,
          "load" => manage.load,
          "match" => manage.match
        }
        |> Map.merge(if(one?(field), do: %{"one" => true}, else: %{}))
    end
  end

  @doc """
  How the rows of a managed argument go to the server, as an AshPhoenix
  form of the action (`AshPhoenix.Form.Auto`) sends them, from the
  `manage_relationship` options (its `type`, `on_lookup`, `on_match` and
  `on_missing`): `%{load: boolean, match: [name] | nil}`.

    * `load`: an update's form reads the record's rows, which it sends
      back, when `manage_relationship` looks the rows up, updates or
      unrelates the matches, or acts on the missing ones (`append`,
      `append_and_remove`, `remove`, `direct_control`); else (`create`)
      the form starts with no rows and sends only the new ones;
    * `match`: an existing row sends its key and, when a match is updated
      (`on_match: :update`, as `direct_control`), the inputs of that update
      (server names); nil when it sends only its key.

  A row without a key is new: it sends the inputs of the create. As in
  AshPhoenix (`only_touched?`), a form sends the rows only once they are
  shown, added or removed.

      iex> PyroManiac.Template.Ash.Actions.manage(PyroManiac.Fixtures.Brew.Recipe, :create_batches, :batches)
      %{load: false, match: nil}
  """
  def manage(resource, action, name) do
    action = if is_atom(action), do: Ash.Resource.Info.action(resource, action), else: action

    with [_ | _] = change <- manage_change(action, name),
         %{} = rel <- Ash.Resource.Info.relationship(resource, change[:relationship] || name) do
      opts = change[:opts] || []

      opts =
        if opts[:type],
          do: Keyword.merge(Ash.Changeset.manage_relationship_opts(opts[:type]), opts),
          else: opts

      opts = Ash.Changeset.ManagedRelationshipHelpers.sanitize_opts(rel, opts)
      helpers = Ash.Changeset.ManagedRelationshipHelpers
      update = helpers.on_match_destination_actions(opts, rel)

      load =
        helpers.on_lookup_read_action(opts, rel) != nil or update != nil or
          helpers.on_missing_destination_actions(opts, rel) != nil

      %{load: load, match: match_inputs(opts[:on_match], rel)}
    else
      _ -> %{load: false, match: nil}
    end
  end

  defp manage_change(action, name) do
    Enum.find_value(Map.get(action, :changes) || [], fn
      %{change: {Ash.Resource.Change.ManageRelationship, opts}} ->
        if opts[:argument] == name, do: opts

      _ ->
        nil
    end)
  end

  # The inputs that a matched row's update takes, without the attribute that
  # the relationship fills.
  defp match_inputs({:update, update}, rel), do: match_inputs({:update, update, nil, nil}, rel)

  defp match_inputs({:update, update, _join, _keys}, rel) when is_atom(update) do
    case Ash.Resource.Info.action(rel.destination, update) do
      nil ->
        nil

      action ->
        for spec <- fields(rel.destination, action, [rel.destination_attribute]),
            do: spec["name"]
    end
  end

  defp match_inputs(_on_match, _rel), do: nil

  @doc """
  The relationship that an argument of an action manages (a
  `manage_relationship` change of the argument), or nil.
  """
  def managed(resource, action, name) do
    Enum.find_value(Map.get(action, :changes) || [], fn
      %{change: {Ash.Resource.Change.ManageRelationship, opts}} ->
        if opts[:argument] == name,
          do: Ash.Resource.Info.relationship(resource, opts[:relationship] || name)

      _ ->
        nil
    end)
  end

  defp row_action(%{destination: dest}), do: Ash.Resource.Info.primary_action(dest, :create)

  # A managed argument of one map (`:pm-input`), not a list of them.
  defp one?(%{type: type}), do: not match?({:array, _}, type) and type != Ash.Type.Array

  @doc "The type of a row of a managed argument (`:pm-each-input`): the values of the related create."
  def row_type(rel) do
    case row_action(rel) do
      nil ->
        {:map, []}

      create ->
        {:map, fields} = form_type(rel.destination, [create.name])

        {:map,
         Keyword.delete(fields, rel.destination_attribute) ++
           [{@rows, {:enum, [rel.destination_attribute]}}]}
    end
  end

  defp plain_spec(resource, action, field, client) do
    case field_kind(field) do
      nil ->
        nil

      kind ->
        relation = relation(resource, field.name)

        %{
          "client" => client,
          "name" => Atom.to_string(field.name),
          "kind" => if(relation, do: "id", else: kind),
          "label" => label(field.name),
          "required" => required?(action, field)
        }
        |> put_options(field, kind)
        |> put_relation(relation)
        |> put_default(field)
        |> put_meaning(PyroManiac.Localize.meaning(field.type, field.constraints || []))
        |> put_input(resource, field)
    end
  end

  # The resource's input of the field (`input :kind, :select`), a component
  # of the runtime's provider.
  defp put_input(spec, resource, field) do
    case PyroManiac.Resource.Info.input(resource, field.name) do
      nil -> spec
      input -> Map.put(spec, "input", PyroManiac.Resource.Input.component(input))
    end
  end

  # The meaning of the field's type (ash_localize): a unit beside a number
  # input, a percentage edited as a percent, a code chosen by its name.
  defp put_meaning(spec, {:unit, unit}),
    do: Map.merge(spec, %{"kind" => "decimal", "unit" => unit})

  defp put_meaning(spec, :percent), do: Map.merge(spec, %{"kind" => "decimal", "percent" => true})

  defp put_meaning(spec, {:rating, out_of}),
    do: Map.merge(spec, %{"kind" => "decimal", "outOf" => out_of})

  defp put_meaning(spec, code) when code in [:territory, :currency_code, :locale, :timezone],
    do: Map.merge(spec, %{"kind" => "string", "display" => Atom.to_string(code)})

  defp put_meaning(spec, _meaning), do: spec

  # A literal default fills the field of a new record; a function's is the server's.
  defp put_default(spec, %{default: default})
       when is_atom(default) and default not in [nil, true, false],
       do: Map.put(spec, "default", Atom.to_string(default))

  defp put_default(spec, %{default: default})
       when is_binary(default) or is_number(default) or is_boolean(default),
       do: Map.put(spec, "default", default)

  defp put_default(spec, _field), do: spec

  @doc "The label of an input or a field: `brew_date` is Brew date, `recipe_id` is Recipe."
  def label(name) do
    text = Atom.to_string(name)
    name = if String.ends_with?(text, "_id"), do: String.slice(text, 0..-4//1), else: text
    Lists.humanize(String.to_atom(name))
  end

  defp required?(action, field) do
    nil? = Map.get(field, :allow_nil?, true)
    default = Map.get(field, :default)
    allowed = Map.get(action, :allow_nil_input) || []
    required = Map.get(action, :require_attributes) || []

    field.name in required or
      (nil? == false and default == nil and field.name not in allowed and
         not Map.get(field, :generated?, false))
  end

  @texts [:notes, :description, :body, :comment, :summary]

  defp field_kind(field) do
    type = Ash.Type.get_type(field.type)

    cond do
      type == Ash.Type.Integer -> "integer"
      type == Ash.Type.Float -> "float"
      type == Ash.Type.Decimal -> "decimal"
      true -> kind_of(Schema.kind(field), field.name)
    end
  end

  defp kind_of(:string, name) when name in @texts, do: "text"
  defp kind_of(:string, _name), do: "string"
  defp kind_of(:boolean, _name), do: "boolean"
  defp kind_of(:date, _name), do: "date"
  defp kind_of(:datetime, _name), do: "datetime"
  defp kind_of(:time, _name), do: "time"
  defp kind_of(:id, _name), do: "id"
  defp kind_of(:number, _name), do: "float"
  defp kind_of({:enum, _}, _name), do: "enum"
  # A list of texts (a tag input) or of enum values (a multi-select).
  defp kind_of({:array, :string}, _name), do: "list"
  defp kind_of({:array, {:enum, _}}, _name), do: "list"
  defp kind_of(_kind, _name), do: nil

  defp put_options(spec, field, "enum") do
    {:enum, values} = Schema.kind(field)

    Map.put(spec, "options", Enum.map(values, &enum_option(field, &1)))
  end

  defp put_options(spec, field, "list") do
    case Schema.kind(field) do
      {:array, {:enum, values}} ->
        Map.put(spec, "options", Enum.map(values, &enum_option(field, &1)))

      _ ->
        spec
    end
  end

  defp put_options(spec, _field, _kind), do: spec

  # The label and the description of an `Ash.Type.Enum`, as a board's lanes
  # and a filter's options show them.
  defp enum_option(field, value) do
    option = %{"value" => Atom.to_string(value), "label" => Boards.value_label(field, value)}

    case Boards.value_description(field, value) do
      nil -> option
      description -> Map.put(option, "description", description)
    end
  end

  defp put_relation(spec, nil), do: spec
  defp put_relation(spec, relation), do: Map.put(spec, "relation", relation)

  @doc """
  The records of a `belongs_to` key `name` of `resource`: the RPC function
  of the destination's primary read (when it is exposed) and the client
  name of its label, `%{"rpc", "label", "search", "large"}`, or nil.
  `search` when the read filters by the label, so a Combobox searches on
  the server (else among the first records); `large` when the read is
  paginated, so the default form takes a Combobox rather than a Select.
  """
  def relation(resource, name) do
    with %{destination: dest} <-
           Enum.find(
             Ash.Resource.Info.relationships(resource),
             &(&1.type == :belongs_to and &1.source_attribute == name)
           ),
         rpc when not is_nil(rpc) <- read_rpc(dest) do
      label = Schema.label_field(dest)
      read = Ash.Resource.Info.primary_action(dest, :read)
      exposed = Schema.exposed(dest, read.name)

      %{
        "rpc" => rpc,
        "label" => if(label, do: Schema.client(dest, label), else: "label"),
        "search" => label != nil and Schema.in_list?(exposed.filter, [label]),
        "large" => read.pagination not in [nil, false]
      }
    else
      _ -> nil
    end
  end

  # Form values -------------------------------------------------------------------

  @doc """
  The type of a form's values (`:pm-form`, `form_fragment`): the inputs that
  every one of `actions` takes (the public attributes that it accepts and
  its public arguments, a managed argument as a list of rows), each
  optional, with the markers of the resource and of the form's actions.
  """
  def form_type(resource, actions) do
    record = PyroManiac.Types.record_fields(resource)

    per =
      for name <- actions,
          action = Ash.Resource.Info.action(resource, name),
          action != nil,
          do: action_inputs(resource, action, record)

    shared =
      case per do
        [] ->
          []

        [first | rest] ->
          Enum.filter(first, fn {n, _} -> Enum.all?(rest, &Keyword.has_key?(&1, n)) end)
      end

    # `@form`: the form's actions, which `pm_action_of(form)` returns: a
    # fragment of several actions shows the inputs of some under
    # `:if={pm_action_of(form) == :update}`.
    {:map, shared ++ [{@marker, {:enum, [resource]}}, {@form, {:enum, Enum.sort(actions)}}]}
  end

  # The actions of a form that the conditions around a node leave: inside
  # `:if={pm_action_of(form) == :update}`, `[:update]`.
  defp narrowed(actions, form_name, env) do
    facts = Map.get(env, :facts, [])

    left =
      for kind <- [:var, :param],
          reduce: actions,
          do: (acc ->
                 Types.enum_left(
                   facts,
                   {:fun, nil, {:pm_action_of, nil}, [{kind, nil, form_name}]},
                   acc
                 ))

    if left == [], do: actions, else: left
  end

  defp action_inputs(resource, action, record) do
    accepted = Map.get(action, :accept) || []
    attributes = for {name, type} <- record, name in accepted, do: {name, optional(type)}

    arguments =
      for %{public?: true, name: name} = arg <- action.arguments,
          name != :expected_version,
          not Keyword.has_key?(attributes, name),
          type = argument_type(resource, action, arg),
          type != nil,
          do: {name, optional(type)}

    attributes ++ arguments
  end

  defp argument_type(resource, action, arg) do
    case managed(resource, action, arg.name) do
      %{} = rel -> {:list, row_type(rel)}
      nil -> PyroManiac.Types.type(Ash.Type.get_type(arg.type), arg.constraints || [])
    end
  end

  defp optional({:optional, _} = t), do: t
  defp optional(t), do: {:optional, t}

  @doc "The attribute that a row's parent fills, of a row's values type (`:pm-each-input`), or nil."
  def rows_of(type) do
    with {:map, fields} <- Types.base(type),
         {:enum, [attribute]} <- Keyword.get(fields, @rows) do
      attribute
    else
      _ -> nil
    end
  end

  @doc "The resource and the actions of a form's values type, or nil."
  def form_of(type) do
    with {:map, fields} <- Types.base(type),
         {:enum, [resource]} <- Keyword.get(fields, @marker),
         {:enum, actions} <- Keyword.get(fields, @form) do
      {resource, actions}
    else
      _ -> nil
    end
  end

  @doc """
  The type of `form.<input>` for an input that only some of the form's
  actions take (`Pyro.Template.Extension.field_type/4`): the input's type
  where the conditions around the read leave only actions that take it
  (`:if={pm_action_of(form) == :update}`), else an error that says where to
  read it; nil when `subject` is no form's values or no action takes it.
  """
  def field_type({kind, type, name} = _subject, key, facts)
      when kind in [:var, :param, :arg] and is_atom(name) do
    with {resource, actions} <- form_of(type) do
      left =
        Types.enum_left(facts, {:fun, nil, {:pm_action_of, nil}, [{kind, nil, name}]}, actions)

      left = if left == [], do: actions, else: left
      record = PyroManiac.Types.record_fields(resource)

      per =
        for a <- actions,
            action = Ash.Resource.Info.action(resource, a),
            action != nil,
            do: {a, action_inputs(resource, action, record)}

      found = for {a, inputs} <- per, Keyword.has_key?(inputs, key), do: a

      cond do
        found == [] -> nil
        Enum.all?(left, &(&1 in found)) -> {:ok, Keyword.fetch!(per[hd(left)], key)}
        true -> {:error, input_of_some(name, key, resource, found, left -- found)}
      end
    end
  end

  def field_type(_subject, _key, _facts), do: nil

  defp input_of_some(name, key, resource, [one], missing),
    do:
      "`#{name}.#{key}` is an input of #{inspect(one)}, but not of #{Enum.map_join(missing, ", ", &inspect/1)} of #{Schema.short(resource)}. Read it only for that action: `:if={pm_action_of(#{name}) == #{inspect(one)}}`."

  defp input_of_some(name, key, resource, found, missing),
    do:
      "`#{name}.#{key}` is an input of #{Enum.map_join(found, ", ", &inspect/1)}, but not of #{Enum.map_join(missing, ", ", &inspect/1)} of #{Schema.short(resource)}. Read it only for those actions: `:if={pm_action_of(#{name}) in #{inspect(found)}}`."

  # Directives --------------------------------------------------------------------

  @doc "Checks `:pm-run`: the call and the event of its node."
  def check_run(%Directive{value: %Call{}}, node, _env), do: {:ok, node}
  def check_run(%Directive{value: %{rows: _}}, node, _env), do: {:ok, node}

  def check_run(%Directive{value: %Expr{} = e} = d, node, env) do
    with {:ok, call} <- rows_call(e, d, env) || call(e, env, ":pm-run"),
         {:ok, _event} <- event(node, env, d) do
      {:ok, Extension.put(node, %{d | value: call})}
    end
  end

  # `add(:lines)`: a new row of the form's managed argument; `remove(line)`:
  # the row of `:pm-each-input`. Nil when the call is neither.
  defp rows_call(%Expr{quoted: {:add, _, [field]}}, d, env) when is_atom(field) do
    with {:ok, name, {resource, actions, fixed}} <- find_form(env, d),
         {:ok, spec} <- input_spec(resource, actions, field, d, fixed),
         :ok <- rows_kind(spec, field, d),
         :ok <- rows_one(spec, field, %{d | name: :"each-input"}),
         {:ok, form} <- form_var(name, d, env) do
      {:ok, %{rows: :add, form: form, client: spec["client"]}}
    end
  end

  defp rows_call(%Expr{quoted: {:remove, _, [{name, _, ctx}]}}, d, env)
       when is_atom(name) and is_atom(ctx) do
    with {:ok, row} <- form_var(name, d, env),
         attribute when attribute != nil <- rows_of(Types.type_of(row)) do
      {:ok, %{rows: :remove, row: row}}
    else
      _ -> nil
    end
  end

  defp rows_call(_e, _d, _env), do: nil

  # `:pm-each-input` repeats for a list of maps, `:pm-input` binds one map.
  defp rows_one(%{"one" => true}, _field, %Directive{name: :input}), do: :ok
  defp rows_one(%{"one" => true}, field, d), do: rows_error(d, field, :one)
  defp rows_one(_spec, _field, %Directive{name: :"each-input"}), do: :ok
  defp rows_one(_spec, field, d), do: rows_error(d, field, :many)

  defp rows_error(d, field, :one),
    do:
      {:error,
       [
         err(
           d,
           "`#{field}` is one map, not a list: `:pm-input={x <- :#{field}}` binds its nested record."
         )
       ]}

  defp rows_error(d, field, :many),
    do:
      {:error,
       [
         err(
           d,
           "`#{field}` is a list of maps: `:pm-each-input={x <- :#{field}}` repeats for each of its rows."
         )
       ]}

  defp rows_kind(%{"kind" => "rows"}, _field, _d), do: :ok

  defp rows_kind(_spec, field, d),
    do:
      {:error,
       [
         err(
           d,
           "`#{field}` is not a managed argument of the form's action: rows are an argument that a `manage_relationship` change takes (`argument :#{field}, {:array, :map}`)."
         )
       ]}

  defp form_var(name, d, env) do
    wrap(
      Types.type_expr(
        %Expr{
          quoted: {name, [line: d.line, column: d.column], nil},
          source: Atom.to_string(name),
          line: d.line,
          column: d.column
        },
        env
      )
    )
    |> case do
      {:ok, %Expr{typed: typed}} -> {:ok, typed}
      error -> error
    end
  end

  @doc "Checks `:pm-if-can`: the call, without running it."
  def check_can(%Directive{value: %Call{}}, node, _env), do: {:ok, node}

  def check_can(%Directive{value: %Expr{} = e} = d, node, env) do
    with {:ok, call} <- call(e, env, ":pm-if-can") do
      {:ok, Extension.put(node, %{d | value: call})}
    end
  end

  @doc "Checks `:pm-confirm`: a text, or an expression of an optional text."
  def check_confirm(%Directive{value: %Expr{typed: t}}, node, _env) when t != nil,
    do: {:ok, node}

  def check_confirm(%Directive{value: %Expr{} = e} = d, node, env) do
    with :ok <- with_run(d, node, ":pm-confirm"),
         {:ok, %Expr{typed: typed} = e} <- wrap(Types.type_expr(e, env)) do
      if Types.type_of(typed) in [:string, {:optional, :string}],
        do: {:ok, Extension.put(node, %{d | value: e})},
        else:
          {:error,
           [
             err(
               e,
               "`:pm-confirm` is the question to ask, a text or nil (no question); `#{e.source}` is #{Types.show(Types.type_of(typed))}."
             )
           ]}
    end
  end

  @doc "Checks `:pm-draft`: `recover`, `guard` or `discard`, beside `:pm-run` or `:pm-form`."
  def check_draft(%Directive{value: mode} = d, node, _env)
      when mode in [:recover, :guard, :discard] do
    if Enum.any?(node.ext, &(&1.name in [:run, :form])),
      do: {:ok, node},
      else: {:error, [err(d, "`:pm-draft` belongs beside `:pm-run` or `:pm-form`.")]}
  end

  def check_draft(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-draft` is `recover` (keeps a draft), `guard` (asks before leaving) or `discard`."
         )
       ]}

  @doc "Checks `:pm-run-form`: a component with `form_fragment`, beside `:pm-run`."
  def check_fragment(%Directive{value: %Expr{quoted: module}} = d, node, _env)
      when is_atom(module) do
    with :ok <- with_run(d, node, ":pm-run-form") do
      case fragment(module) do
        nil ->
          {:error,
           [
             err(
               d,
               "`#{inspect(module)}` is not a form fragment: a component with `form_fragment Resource, actions: [...]`."
             )
           ]}

        _ ->
          {:ok, node}
      end
    end
  end

  def check_fragment(d, _node, _env),
    do:
      {:error,
       [err(d, "`:pm-run-form` names a component: `:pm-run-form={MyAppWeb.BatchFields}`.")]}

  @doc "The `form_fragment` of a component (`PyroManiac.FormFragment`), or nil."
  def fragment(module) do
    with {:module, _} <- Code.ensure_compiled(module),
         true <- PyroManiac.Template.Ash.Check.exports?(module, :spark_dsl_config, 0) do
      module
      |> Spark.Dsl.Extension.get_entities([:component])
      |> Enum.find(&match?(%PyroManiac.FormFragment{}, &1))
    else
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp with_run(d, node, what) do
    if Enum.any?(node.ext, &(&1.name == :run)),
      do: :ok,
      else: {:error, [err(d, "`#{what}` belongs beside `:pm-run`.")]}
  end

  defp wrap({:ok, e}), do: {:ok, e}
  defp wrap({:error, e}), do: {:error, [e]}

  @doc """
  The event that `:pm-run` attaches to: a component's `navigation event:`, its
  `click`, `select` or `run`; an element's `click`.
  """
  def event(%Component{module: module}, env, d) do
    ir = env[:component] && env.component.(module)
    name = inspect(module) |> String.split(".") |> List.last()

    cond do
      ir == nil ->
        {:error, [err(d, "`:pm-run` needs a component that Pyro knows.")]}

      match?(%{event: e} when e != nil, ir.navigation) ->
        {:ok, ir.navigation.event}

      event = Enum.find(ir.events, &(&1.name in [:click, :select, :run])) ->
        {:ok, event.name}

      true ->
        {:error,
         [
           err(
             d,
             "#{name} has no event that `:pm-run` runs on (`click`, `select`, `run`, or its `navigation event:`)."
           )
         ]}
    end
  end

  def event(%Element{}, _env, _d), do: {:ok, :click}

  def event(_node, _env, d),
    do: {:error, [err(d, "`:pm-run` belongs on a component or an element.")]}

  # `:pm-form` ---------------------------------------------------------------------

  @doc """
  Checks `:pm-form` on an element or a component: `:pm-form={update(b)}`, or
  with a name, `:pm-form={f <- update(b)}` (default `form`). The name is the
  form's values in the subtree; each form fragment inside gets them as its
  `form`, and each Steps inside is the form's steps (`check_steps/3`).
  """
  def check_form(%Directive{value: %{call: %Call{}}}, node, _env), do: {:ok, node}

  def check_form(%Directive{value: %{call: %Expr{} = call_e, name: name}} = d, node, env) do
    with {:ok, call} <- call(call_e, env, ":pm-form"),
         :ok <- form_kind(call, d) do
      type = form_type(call.resource, [call.fun])

      node =
        node
        |> fill_fragments(name, env)
        |> mark_children()
        |> Extension.put(%{d | value: %{call: call, name: name}})

      {:ok, node, %{name => type}}
    end
  end

  def check_form(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-form` is an action call: `:pm-form={update(b)}`, `:pm-form={f <- create(Batch)}`."
         )
       ]}

  defp form_kind(%Call{kind: kind}, _d) when kind in [:create, :update, :action], do: :ok

  defp form_kind(%Call{kind: kind}, d),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-form` is a form of a create, an update or a generic action; this is a #{kind}."
         )
       ]}

  # A form fragment in the subtree takes the form's values as its prop; in
  # the rows of `:pm-each-input={line <- :lines}`, the row's values (a fragment of
  # the related resource's create).
  defp fill_fragments(%{children: children} = node, name, env) do
    name = row_name(node) || name
    %{node | children: Enum.map(children, &fill_fragment(&1, name, env))}
  end

  defp row_name(%{ext: ext}) when is_list(ext) do
    Enum.find_value(ext, fn
      %Directive{name: name, value: %Expr{quoted: {:<-, _, [{row, _, ctx}, _]}}}
      when name in [:"each-input", :input] and is_atom(row) and is_atom(ctx) ->
        row

      %Directive{name: name, value: %{name: row}} when name in [:"each-input", :input] ->
        row

      _ ->
        nil
    end)
  end

  defp row_name(_node), do: nil

  defp fill_fragment(%Component{module: module} = c, name, env) do
    name = row_name(c) || name
    c = fill_fragments(c, name, env)

    case fragment(module) do
      %{as: as} ->
        prop = Atom.to_string(as)

        if Enum.any?(c.attrs, &(&1.name == prop)) do
          c
        else
          value = %Expr{
            quoted: {name, [line: c.line, column: c.column], nil},
            source: Atom.to_string(name),
            line: c.line,
            column: c.column
          }

          %{
            c
            | attrs: c.attrs ++ [%Attr{name: prop, value: value, line: c.line, column: c.column}]
          }
        end

      nil ->
        c
    end
  end

  defp fill_fragment(%{children: _} = n, name, env), do: fill_fragments(n, name, env)
  defp fill_fragment(%{then: _} = n, name, env), do: %{n | then: fill_fragment(n.then, name, env)}
  defp fill_fragment(n, _name, _env), do: n

  # `:pm-each-input` --------------------------------------------------------------------

  @doc """
  Checks `:pm-each-input={line <- :lines}`: the node repeats for each row of a
  managed argument of the form (`fields/3`, kind `rows`); `line` is a row's
  values, whose fields `:pm-field={line[:kegs]}` fills.
  """
  def check_inputs(%Directive{value: %{field: _}}, node, _env), do: {:ok, node}

  def check_inputs(
        %Directive{value: %Expr{quoted: {:<-, _, [{name, _, ctx}, field]}}} = d,
        node,
        env
      )
      when is_atom(name) and is_atom(ctx) and is_atom(field) do
    with {:ok, form_name, {resource, actions, fixed}} <- find_form(env, d),
         actions = narrowed(actions, form_name, env),
         {:ok, spec} <- input_spec(resource, actions, field, d, fixed),
         :ok <- rows_kind(spec, field, d),
         :ok <- rows_one(spec, field, d),
         {:ok, form} <- form_var(form_name, d, env) do
      rel =
        Enum.find_value(actions, fn a ->
          managed(resource, Ash.Resource.Info.action(resource, a), field)
        end)

      value = %{name: name, field: field, client: spec["client"], form: form}
      {:ok, Extension.put(node, %{d | value: value}), %{name => row_type(rel)}}
    end
  end

  def check_inputs(%Directive{name: :input} = d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-input` names the nested record and the managed argument: `:pm-input={address <- :address}`."
         )
       ]}

  def check_inputs(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-each-input` names a row and the managed argument: `:pm-each-input={line <- :lines}`."
         )
       ]}

  # Steps -------------------------------------------------------------------------

  @doc """
  Marks each Steps inside `node` (a Steps root of a form: a component with
  `value`, a `panel` slot and members with a `status`) with `:pm-steps`, so
  its check makes it the steps of the form. `:pm-form` calls it on its
  subtree, `form_fragment` on its template.
  """
  def mark_steps(nodes) when is_list(nodes), do: Enum.map(nodes, &mark_node/1)

  defp mark_children(%{children: children} = node), do: %{node | children: mark_steps(children)}

  defp mark_node(%Component{module: module} = c) do
    c = %{c | children: mark_steps(c.children), slots: Enum.map(c.slots, &mark_children/1)}

    if steps_root?(module) and not Enum.any?(c.ext, &(&1.name == :steps)) do
      directive = %Directive{
        name: :steps,
        extension: PyroManiac.Template.Ash,
        line: c.line,
        column: c.column
      }

      %{c | ext: c.ext ++ [directive]}
    else
      c
    end
  end

  defp mark_node(%Pyro.Template.If{} = n),
    do: %{n | then: mark_node(n.then), else: n.else && mark_node(n.else)}

  defp mark_node(%Pyro.Template.For{} = n), do: %{n | body: mark_node(n.body)}
  defp mark_node(%{children: _} = n), do: mark_children(n)
  defp mark_node(n), do: n

  defp steps_root?(module) do
    with true <- Pyro.Component.component?(module),
         %{} = ir <- Pyro.Component.Info.ir(module),
         true <- Enum.any?(ir.props, &(&1.name == :value)),
         %{member: member} when member != nil <-
           Enum.find(ir.slots, &(&1.member != nil)),
         true <- Enum.any?(ir.slots, &(&1.name == :panel)),
         %{} = m <- Pyro.Component.Info.ir(member) do
      Enum.any?(m.props, &(&1.name == :status)) and Enum.any?(m.props, &(&1.name == :optional))
    else
      _ -> false
    end
  rescue
    _ -> false
  end

  @doc """
  Checks `:pm-steps` on a Steps of a form: each Step (`<Step value="basics"
  label="The beer" optional>inputs</Step>`) gets its label as its
  content; its inputs go to the panel, shown while the step is current.
  The form's state of the steps is a hidden binding: `current`, `label` and
  `actions` (Back and Next).
  """
  def check_steps(%Directive{value: %{steps: _}}, node, _env), do: {:ok, node}

  def check_steps(%Directive{} = d, %Component{} = node, env) do
    member = Enum.find(Pyro.Component.Info.ir(node.module).slots, &(&1.member != nil)).member

    with {:ok, _name, _form} <- find_form_for_steps(env, d),
         {:ok, form_name, _} <- find_form(env, d),
         {:ok, form} <- form_var(form_name, d, env),
         {:ok, steps} <- step_specs(node, member, d) do
      hidden = PyroManiac.Template.Ash.hidden(d)
      fields = step_fields(steps)
      ref = hidden_ref(hidden, d)

      children =
        Enum.map(node.children, fn
          %Component{module: ^member} = c -> step_label(c, steps)
          other -> other
        end)

      panel = Enum.flat_map(steps, &step_panel(&1, ref, d)) ++ [ref.(:actions)]
      slot = %SlotEntry{name: :panel, line: d.line, column: d.column, children: panel}

      attrs =
        node.attrs ++
          [
            %Attr{name: "value", value: ref.(:current), line: d.line, column: d.column},
            %Attr{name: "panel_label", value: ref.(:label), line: d.line, column: d.column}
          ]

      specs =
        Enum.map(steps, fn s ->
          %{
            "value" => s.value,
            "label" => s.label,
            "optional" => s.optional,
            "fields" => Map.fetch!(fields, s.value)
          }
        end)

      node = %{node | children: children, slots: node.slots ++ [slot], attrs: attrs}
      value = %{steps: specs, form: form}

      {:ok, Extension.put(node, %{d | value: value}),
       %{hidden => {:map, [current: :string, label: :string, actions: :string]}}}
    end
  end

  def check_steps(d, _node, _env),
    do: {:error, [err(d, "`:pm-steps` belongs on a Steps inside a form.")]}

  # `hidden.key`, an expression of the steps' hidden binding.
  defp hidden_ref(hidden, d) do
    meta = [line: d.line, column: d.column]

    fn key ->
      quoted = {{:., meta, [{hidden, meta, nil}, key]}, [no_parens: true] ++ meta, []}
      %Expr{quoted: quoted, source: "#{hidden}.#{key}", line: d.line, column: d.column}
    end
  end

  # A Step of the form shows its label; its inputs go to the panel.
  defp step_label(c, steps) do
    step = Enum.find(steps, &(&1.line == c.line and &1.column == c.column))
    %{c | attrs: Enum.reject(c.attrs, &(&1.name == "label")), children: [step.label_node]}
  end

  # A step's content in the panel, shown while it is the current step.
  defp step_panel(step, ref, d) do
    %Expr{quoted: current, source: source} = ref.(:current)
    meta = [line: d.line, column: d.column]

    condition = %Expr{
      quoted: {:==, meta, [current, step.value]},
      source: "#{source} == #{inspect(step.value)}",
      line: d.line,
      column: d.column
    }

    for child <- step.content,
        significant?(child),
        do: %Pyro.Template.If{condition: condition, then: child}
  end

  defp find_form_for_steps(env, d) do
    case find_form(env, d) do
      {:ok, _, _} = ok ->
        ok

      {:error, _} ->
        {:error,
         [
           err(
             d,
             "Steps whose steps hold inputs belong in a form: inside `<form :pm-form={create(Recipe)}>`, or in a component with `form_fragment`."
           )
         ]}
    end
  end

  defp significant?(%Pyro.Template.Text{text: text}), do: String.trim(text) != ""
  defp significant?(_node), do: true

  defp step_specs(node, member, d) do
    steps =
      for %Component{module: ^member} = c <- node.children do
        value =
          Enum.find_value(c.attrs, fn %Attr{name: n, value: v} -> n == "value" && text(v) end)

        label = Enum.find(c.attrs, &(&1.name == "label"))
        optional = Enum.find(c.attrs, &(&1.name == "optional"))

        %{
          line: c.line,
          column: c.column,
          value: value,
          label: label && text(label.value),
          label_node: label_node(label, c),
          optional: optional != nil and optional.value not in [false, {:string, "false"}],
          content: c.children
        }
      end

    cond do
      steps == [] ->
        {:error,
         [
           err(
             d,
             "The steps of a form have a Step for each step: `<Step value=\"basics\" label=\"The beer\">inputs</Step>`."
           )
         ]}

      Enum.any?(steps, &(not is_binary(&1.value))) ->
        {:error,
         [
           err(
             d,
             "Each Step of a form has a text `value`: `<Step value=\"basics\" label=\"The beer\">`."
           )
         ]}

      Enum.any?(steps, &(&1.label_node == nil)) ->
        {:error,
         [
           err(
             d,
             "Each Step of a form has a `label`; its content is its inputs: `<Step value=\"basics\" label=\"The beer\">`."
           )
         ]}

      true ->
        {:ok, steps}
    end
  end

  defp label_node(nil, _c), do: nil

  defp label_node(%Attr{value: {:string, text}}, c),
    do: %Pyro.Template.Text{text: text, line: c.line, column: c.column}

  defp label_node(%Attr{value: %Expr{} = e}, _c), do: e
  defp label_node(_attr, _c), do: nil

  defp text({:string, text}), do: text
  defp text(_value), do: nil

  # The server names of the inputs (`:pm-field={:name}`) in each step's content.
  defp step_fields(steps) do
    Map.new(steps, fn step ->
      names = Pyro.Template.reduce(step.content, [], &(&2 ++ field_names(&1)))
      {step.value, Enum.uniq(names)}
    end)
  end

  defp field_names(%{ext: ext}),
    do:
      for(
        %Directive{name: :field, value: %Expr{quoted: f}} <- ext,
        is_atom(f),
        do: Atom.to_string(f)
      )

  defp field_names(_node), do: []

  # `:pm-field` on an input --------------------------------------------------------

  @doc """
  Checks `:pm-field={:notes}` on an input component (one that declares
  `form_field`) inside a form (`:pm-form`, or a form fragment's values): adds
  its `label` and `required`.
  """
  def check_input(%Directive{value: %{spec: _}}, node, _env), do: {:ok, node}

  def check_input(%Directive{value: %Expr{quoted: field}} = d, %Component{} = node, env)
      when is_atom(field) do
    with {:ok, form_name, form} <- find_form(env, d) do
      input(d, node, env, form_name, form, field)
    end
  end

  # `line[:kegs]`: a field of a row of `:pm-each-input`, or of another form's values.
  def check_input(
        %Directive{value: %Expr{quoted: {{:., _, [Access, :get]}, _, [{name, _, ctx}, field]}}} =
          d,
        %Component{} = node,
        env
      )
      when is_atom(name) and is_atom(ctx) and is_atom(field) do
    with {:ok, typed} <- form_var(name, d, env) do
      case form_of(Types.type_of(typed)) do
        nil ->
          {:error,
           [
             err(
               d,
               "`#{name}` is not the values of a form; `#{name}[:#{field}]` names a field of a row of `:pm-each-input`."
             )
           ]}

        {resource, actions} ->
          input(d, node, env, name, {resource, actions, fixed_of(Types.type_of(typed))}, field)
      end
    end
  end

  def check_input(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-field` names a field of the form: `:pm-field={:notes}`, or `:pm-field={line[:kegs]}`."
         )
       ]}

  defp input(d, node, env, form_name, {resource, actions, fixed}, field) do
    ir = env[:component] && env.component.(node.module)
    name = inspect(node.module) |> String.split(".") |> List.last()

    with {:ok, spec} <- input_spec(resource, narrowed(actions, form_name, env), field, d, fixed),
         :ok <- form_field(ir, name, d),
         {:ok, form} <- form_var(form_name, d, env),
         {:ok, options} <- options_read(node, spec, resource, field, env) do
      event = Enum.find(ir.events, &(&1.name in [:input, :change]))

      node =
        node
        |> put_attr(ir, :label, {:string, spec["label"]}, d)
        |> put_attr(ir, :required, if(spec["required"], do: true), d)

      value = %{
        spec: spec,
        form: form,
        event: event && event.name,
        ir: ir.form_field,
        options: options
      }

      {:ok, Extension.put(node, %{d | value: value})}
    end
  end

  # `<Combobox :pm-field={:brewer_id} :pm-options="brewers <- Staff.read where active
  # == true sort name">`: the options of a `belongs_to` key are the records
  # of that read (of the key's destination) rather than of its primary read.
  defp options_read(node, spec, resource, field, env) do
    case Enum.find(node.ext, &(&1.name == :options)) do
      nil ->
        {:ok, nil}

      %Directive{value: %Query{} = q} = read ->
        destination =
          Enum.find_value(Ash.Resource.Info.relationships(resource), fn
            %{type: :belongs_to, source_attribute: ^field, destination: dest} -> dest
            _ -> nil
          end)

        with :ok <- options_key(read, spec, destination, field),
             {:ok, q} <- resolved(q, env),
             :ok <- options_query(read, q, destination) do
          {:ok, q}
        end

      _read ->
        {:ok, nil}
    end
  end

  defp resolved(%Query{resolved: nil} = q, env), do: Check.query(q, env)
  defp resolved(q, _env), do: {:ok, q}

  defp options_key(_read, %{"relation" => %{}}, destination, _field) when destination != nil,
    do: :ok

  defp options_key(read, _spec, _destination, field),
    do:
      {:error,
       [
         err(
           read,
           "`:pm-options` gives the options of a `belongs_to` key, read from the related resource; `#{field}` is not one with an exposed read."
         )
       ]}

  defp options_query(read, q, destination) do
    cond do
      q.source.type != :action ->
        {:error,
         [
           err(
             read,
             "The options of an input are read by an action of #{Schema.short(destination)}: `:pm-options=\"o <- #{Schema.short(destination)}.read where ...\"`."
           )
         ]}

      q.resolved.resource != destination ->
        {:error,
         [
           err(
             read,
             "The options of this input are records of #{Schema.short(destination)}; this read is of #{Schema.short(q.resolved.resource)}."
           )
         ]}

      q.page != nil ->
        {:error,
         [
           err(
             read,
             "The options of an input read their own pages; leave out `page` and `limit`."
           )
         ]}

      true ->
        :ok
    end
  end

  defp fixed_of(type) do
    case rows_of(type) do
      nil -> []
      attribute -> [attribute]
    end
  end

  # The form of the subtree: the values of an enclosing `:pm-form` or a form
  # fragment's prop, rather than a row of `:pm-each-input` (which `line[:x]` names).
  defp find_form(env, d) do
    candidates =
      Enum.map(Map.get(env, :params, %{}), & &1) ++ Enum.map(Map.get(env, :props, %{}), & &1)

    forms =
      for {name, type} <- candidates,
          {resource, actions} <- [form_of(type)],
          do: {rows_of(type) != nil, name, {resource, actions, fixed_of(type)}}

    case Enum.sort_by(forms, &elem(&1, 0)) do
      [{_row?, name, found} | _] ->
        {:ok, name, found}

      [] ->
        {:error,
         [
           err(
             d,
             "`:pm-field` fills an input of a form: put it inside `<form :pm-form={update(record)}>`, or in a component with `form_fragment`."
           )
         ]}
    end
  end

  # The input of every action of the form; its spec is the first action's,
  # required when every action requires it.
  defp input_spec(resource, actions, field, d, fixed) do
    per =
      for name <- actions,
          action = Ash.Resource.Info.action(resource, name),
          action != nil,
          do: {name, fields(resource, action, fixed)}

    text = Atom.to_string(field)
    found = for {a, specs} <- per, spec = Enum.find(specs, &(&1["name"] == text)), do: {a, spec}
    missing = for {a, _} <- per, not Keyword.has_key?(found, a), do: a

    case {found, missing} do
      {[{_a, spec} | _], []} ->
        {:ok, Map.put(spec, "required", Enum.all?(found, fn {_, s} -> s["required"] end))}

      {[], _} ->
        specs = per |> Enum.flat_map(&elem(&1, 1)) |> Enum.uniq_by(& &1["name"])

        {:error,
         [
           err(
             d,
             "`#{Enum.map_join(actions, ", ", &inspect/1)}` of #{Schema.short(resource)} takes no input `#{field}`; its inputs: #{Enum.map_join(specs, ", ", & &1["name"])}."
           )
         ]}

      {_, missing} ->
        {:error,
         [
           err(
             d,
             "`#{field}` is an input of #{Enum.map_join(Keyword.keys(found), ", ", &inspect/1)}, but not of #{Enum.map_join(missing, ", ", &inspect/1)} of #{Schema.short(resource)}. Show it only for #{if(length(found) == 1, do: "that action", else: "those actions")}: `<div :if={pm_action_of(form) #{if(length(found) == 1, do: "== #{inspect(elem(hd(found), 0))}", else: "in #{inspect(Keyword.keys(found))}")}}>`, or write a fragment of its own."
           )
         ]}
    end
  end

  defp form_field(%{form_field: %{}}, _name, _d), do: :ok

  defp form_field(_ir, name, d),
    do:
      {:error,
       [
         err(
           d,
           "#{name} declares no `form_field`, which `:pm-field` fills. Use an input that declares it (TextInput, Select, Checkbox, DateInput, Textarea)."
         )
       ]}

  defp put_attr(node, _ir, _prop, nil, _d), do: node

  defp put_attr(node, ir, prop, value, d) do
    name = Atom.to_string(prop)

    if Enum.any?(ir.props, &(&1.name == prop)) and not Enum.any?(node.attrs, &(&1.name == name)) do
      value =
        case value do
          true -> %Expr{quoted: true, source: "true", line: d.line, column: d.column}
          other -> other
        end

      %{
        node
        | attrs: node.attrs ++ [%Attr{name: name, value: value, line: d.line, column: d.column}]
      }
    else
      node
    end
  end

  # `:pm-inline-edit` on a column -------------------------------------------------------------

  @doc """
  Checks `:pm-inline-edit={update(b)}` on a `:pm-column` column of a DataTable with
  `:pm-read`: the field is an input of the update.
  """
  def check_edit(%Directive{value: %{spec: _}}, node, _env), do: {:ok, node}

  def check_edit(%Directive{value: %Expr{quoted: {fun, _, [_ | _]}}} = d, %SlotEntry{} = s, env)
      when is_atom(fun) do
    with {:ok, field} <- column_field(s, d),
         {:ok, resource} <- parent_resource(env, d),
         {:ok, action} <- edit_action(resource, fun, d),
         {:ok, rpc} <- surface(resource, fun, d),
         {:ok, spec} <- edit_spec(resource, action, field, d) do
      value = %{
        spec: spec,
        resource: resource,
        action: fun,
        rpc: rpc,
        column: Atom.to_string(field)
      }

      {:ok, Extension.put(s, %{d | value: value})}
    end
  end

  def check_edit(d, _node, _env),
    do:
      {:error,
       [err(d, "`:pm-inline-edit` names the update of the row: `:pm-inline-edit={update(b)}`.")]}

  defp column_field(%SlotEntry{ext: ext}, d) do
    case Enum.find(ext, &(&1.name == :column)) do
      %Directive{value: %Expr{quoted: field}} when is_atom(field) ->
        {:ok, field}

      %Directive{value: %{field: field}} when is_atom(field) ->
        {:ok, field}

      _ ->
        {:error,
         [
           err(
             d,
             "`:pm-inline-edit` belongs on a `:pm-column` column: `<:col :pm-column={:stage} :pm-inline-edit={update(b)} />`."
           )
         ]}
    end
  end

  # The resource of the rows: a read of an action's, or the destination of a
  # read of a record's relationship (`{employee}.addresses`), which the read's
  # check resolved.
  defp parent_resource(env, d) do
    with %Component{ext: ext} <- env[:parent],
         %Directive{value: %Query{} = q} <- Enum.find(ext, &(&1.name == :read)),
         {:ok, resource} <- read_resource(q, env) do
      {:ok, resource}
    else
      _ ->
        {:error,
         [
           err(
             d,
             "`:pm-inline-edit` belongs on a column of a DataTable with a `:pm-read` of records of a resource."
           )
         ]}
    end
  end

  defp read_resource(%Query{resolved: %{resource: resource}}, _env) when is_atom(resource),
    do: {:ok, resource}

  defp read_resource(%Query{source: %{type: :action} = s}, _env),
    do: Schema.resource(s.module, s.alias)

  defp read_resource(%Query{} = q, env),
    do: PyroManiac.Template.Ash.Check.records_resource(q, env)

  defp edit_action(resource, fun, d) do
    case Ash.Resource.Info.action(resource, fun) do
      %{type: :update} = action ->
        {:ok, action}

      _ ->
        {:error,
         [
           err(
             d,
             "`:pm-inline-edit` runs an update of #{Schema.short(resource)}; it has no update #{inspect(fun)}."
           )
         ]}
    end
  end

  defp edit_spec(resource, action, field, d) do
    case Enum.find(fields(resource, action), &(&1["name"] == Atom.to_string(field))) do
      nil ->
        {:error,
         [
           err(
             d,
             "`#{action.name}` of #{Schema.short(resource)} does not accept `#{field}`, which the column edits."
           )
         ]}

      spec ->
        {:ok, spec}
    end
  end
end
