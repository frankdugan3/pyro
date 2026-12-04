defmodule PyroManiac.Solid.Client do
  @moduledoc """
  The names and the shapes of AshTypescript, for the Solid client.

  The client reads and runs each action with the RPC functions that
  `mix ash_typescript.codegen` generates. This module gives what the client
  needs to call them: the name of the RPC function of an action
  (`rpc_function/2`), the client name of a field (`field/2`), the field
  selection of a read (`selection/2`), and the filter and the sort input of
  PyroManiac in the form of the client (`filter/2`, `sort/2`).
  """

  alias AshTypescript.FieldFormatter
  alias AshTypescript.Rpc.Codegen.FunctionNames
  alias AshTypescript.Rpc.LoadRestrictions

  @doc "The client name of a field of a resource (the `field_names` of AshTypescript apply)."

  def field(resource, name) when is_binary(name) do
    field(resource, String.to_existing_atom(name))
  rescue
    ArgumentError ->
      FieldFormatter.format_field_name(name, AshTypescript.output_field_formatter())
  end

  def field(resource, name) when is_atom(name) do
    if resource && Ash.Resource.Info.resource?(resource) &&
         AshTypescript.Resource in Spark.extensions(resource) do
      FieldFormatter.format_field_for_client(
        name,
        resource,
        AshTypescript.output_field_formatter()
      )
    else
      FieldFormatter.format_field_name(name, AshTypescript.output_field_formatter())
    end
  end

  @doc """
  The name of a field in a filter or a sort of a request: the name of Ash in
  the format of the input (`brew_date` gives `brewDate`, `late?` gives
  `late?`).

  AshTypescript reads the names of a filter and a sort with the input
  formatter only: the `field_names` of a resource (`late?` is `isLate` in
  the records) do not apply there. A filter on `isLate` would ask for a
  field `is_late`, which does not exist.
  """

  def request_field(name), do: FieldFormatter.format_field_name(name, request_formatter())

  # The form of the names of a request: the camel case of the client, which
  # `PyroManiac.Solid.InputFormatter` reads back (segment by segment).
  defp request_formatter do
    case AshTypescript.Rpc.input_field_formatter() do
      {PyroManiac.Solid.InputFormatter, _} -> :camel_case
      formatter -> formatter
    end
  end

  @doc """
  The client names of the arguments of a move action (`PyroManiac.Ordering`
  and `PyroManiac.KanBan`): `target` (`target_id`) and `placement`.
  """

  def move_arguments do
    formatter = request_formatter()

    %{
      "target" => FieldFormatter.format_field_name(:target_id, formatter),
      "placement" => FieldFormatter.format_field_name(:placement, formatter)
    }
  end

  @doc """
  The client names of a path of relationships and a field, from `resource`.
  """

  def path(_resource, []), do: []

  def path(resource, [name | rest]) do
    next =
      case resource && Ash.Resource.Info.relationship(resource, name) do
        %{destination: destination} -> destination
        _ -> nil
      end

    [field(resource, name) | path(next, rest)]
  end

  @doc "The rpc action of an action of a resource, or `nil`."

  def rpc_action(resource, action) do
    resource
    |> rpc_actions()
    |> Enum.filter(&(&1.action == action))
    |> Enum.sort_by(&(&1.get? || &1.get_by not in [nil, []]))
    |> List.first()
  end

  @doc """
  Whether the rpc action can load `path` (a list of field names): its
  `allowed_loads` or its `denied_loads`, the rules of AshTypescript
  (`AshTypescript.Rpc.LoadRestrictions`). Without an rpc action, any path.
  """

  def load_allowed?(nil, _path), do: true

  def load_allowed?(rpc_action, path) do
    restrictions =
      cond do
        not is_nil(Map.get(rpc_action, :allowed_loads)) -> {:allow, rpc_action.allowed_loads}
        not is_nil(Map.get(rpc_action, :denied_loads)) -> {:deny, rpc_action.denied_loads}
        true -> :none
      end

    LoadRestrictions.check!(
      path,
      LoadRestrictions.normalize(restrictions)
    ) == :ok
  catch
    {:load_not_allowed, _paths} -> false
    {:load_denied, _paths} -> false
  end

  @doc "Every rpc action of a resource, in its domain."

  def rpc_actions(resource) do
    with domain when not is_nil(domain) <- Ash.Resource.Info.domain(resource),
         true <- AshTypescript.Rpc in Spark.extensions(domain) do
      domain
      |> AshTypescript.Rpc.Info.typescript_rpc()
      |> Enum.filter(&(&1.resource == resource))
      |> Enum.flat_map(& &1.rpc_actions)
    else
      _ -> []
    end
  end

  @doc "The name of the generated RPC function of an action, or `nil` without an rpc action."

  def rpc_function(resource, action) do
    case rpc_action(resource, action) do
      nil -> nil
      rpc -> FunctionNames.execution(rpc.name)
    end
  end

  @doc "The name of the generated validation function of an action, or `nil`."

  def validation_function(resource, action) do
    case rpc_action(resource, action) do
      nil -> nil
      rpc -> FunctionNames.validation(rpc.name)
    end
  end

  # Selection ----------------------------------------------------------------

  @doc """
  The field selection of AshTypescript for a list of paths of a resource.

  A path is a list of names: relationships, then an attribute, a
  calculation, or an aggregate (`[:recipe, :name]`). A path that ends at a
  relationship selects the primary key and the default label of the
  destination. The primary key of each level is always selected. A path that
  does not resolve to a public field is left out.

      selection(Brewery.Batch, [[:batch_number], [:recipe, :name]])
      #=> ["id", "batchNumber", %{"recipe" => ["id", "name"]}]
  """

  def selection(resource, paths) do
    tree = Enum.reduce(paths, %{}, &put_path(&2, List.wrap(&1)))
    render_selection(resource, tree)
  end

  defp put_path(tree, []), do: tree

  defp put_path(tree, [name]) when is_atom(name) do
    Map.update(tree, name, :leaf, & &1)
  end

  defp put_path(tree, [name | rest]) when is_atom(name) do
    Map.update(tree, name, put_path(%{}, rest), fn
      :leaf -> put_path(%{}, rest)
      sub -> put_path(sub, rest)
    end)
  end

  defp put_path(tree, _other), do: tree

  defp render_selection(resource, tree) do
    tree =
      resource
      |> Ash.Resource.Info.primary_key()
      |> Enum.reduce(tree, &Map.put_new(&2, &1, :leaf))

    {plain, nested} =
      tree
      |> Enum.sort_by(fn {name, _} -> name end)
      |> Enum.reduce({[], []}, &select_entry(resource, &1, &2))

    Enum.reverse(plain) ++ Enum.reverse(nested)
  end

  defp select_entry(resource, {name, sub}, {plain, nested}) do
    case kind(resource, name) do
      {:relationship, destination} ->
        sub = if sub == :leaf, do: default_tree(destination), else: sub
        {plain, [%{field(resource, name) => render_selection(destination, sub)} | nested]}

      :field ->
        {[field(resource, name) | plain], nested}

      nil ->
        {plain, nested}
    end
  end

  defp default_tree(resource) do
    case label_field(resource) do
      nil -> %{}
      label -> %{label => :leaf}
    end
  end

  @doc "The `default_label` of a resource, or `nil`."

  def label_field(resource) do
    if PyroManiac.Resource in Spark.extensions(resource) do
      PyroManiac.Resource.Info.default_label(resource)
    end
  rescue
    _ -> nil
  end

  @doc """
  The kind of a name of a resource: `{:relationship, destination}`, `:field`
  (a public attribute, calculation, or aggregate), or `nil`.
  """

  def kind(resource, name) do
    cond do
      relationship = Ash.Resource.Info.public_relationship(resource, name) ->
        {:relationship, relationship.destination}

      Ash.Resource.Info.public_attribute(resource, name) ->
        :field

      Ash.Resource.Info.public_aggregate(resource, name) ->
        :field

      calculation = Ash.Resource.Info.public_calculation(resource, name) ->
        if Enum.any?(calculation.arguments, &(not &1.allow_nil? and is_nil(&1.default))),
          do: nil,
          else: :field

      true ->
        nil
    end
  end

  @doc """
  The paths of an Ash load statement (`[:a, b: [:c, d: [:e]]]`), for
  `selection/2`.
  """

  def load_paths(loads) when is_list(loads), do: Enum.flat_map(loads, &load_paths/1)

  def load_paths({name, nested}) when is_atom(name) and is_list(nested),
    do: [[name] | Enum.map(load_paths(nested), &[name | &1])]

  def load_paths({name, %Ash.Query{} = query}) when is_atom(name) do
    selected = query.select || []
    loads = query.load || []

    [[name] | Enum.map(Enum.map(selected, &[&1]) ++ load_paths(loads), &[name | &1])]
  end

  def load_paths({name, nested}) when is_atom(name) and is_atom(nested),
    do: [[name], [name, nested]]

  def load_paths({name, _other}) when is_atom(name), do: [[name]]
  def load_paths(name) when is_atom(name), do: [[name]]
  def load_paths(_other), do: []

  # Filter and sort ----------------------------------------------------------

  @doc """
  An Ash filter input of PyroManiac (string keys, snake case, the operators
  by name) in the form of a request of AshTypescript: the names of the
  fields (`request_field/1`) and of the operators.

      filter(Brewery.Batch, %{"brew_date" => %{"greater_than" => "2026-01-01"}})
      #=> %{"brewDate" => %{"greaterThan" => "2026-01-01"}}

      filter(Brewery.Batch, %{"late?" => %{"eq" => true}})
      #=> %{"late?" => %{"eq" => true}}
  """

  def filter(_resource, nil), do: nil

  def filter(resource, list) when is_list(list), do: Enum.map(list, &filter(resource, &1))

  def filter(resource, %{} = filter) do
    Map.new(filter, fn
      {key, value} when key in ["and", "or", :and, :or] ->
        {to_string(key), value |> List.wrap() |> Enum.map(&filter(resource, &1))}

      {key, value} when key in ["not", :not] ->
        {"not", value |> List.wrap() |> Enum.map(&filter(resource, &1))}

      {key, value} ->
        name = to_name(resource, key)

        case name && kind(resource, name) do
          {:relationship, destination} -> {request_field(name), filter(destination, value)}
          _ -> {request_field(name || key), operators(value)}
        end
    end)
  end

  def filter(_resource, other), do: other

  defp operators(%{} = predicates) do
    Map.new(predicates, fn {operator, value} ->
      {FieldFormatter.format_field_name(to_string(operator), :camel_case), value}
    end)
  end

  defp operators(other), do: other

  @doc """
  A sort input string of PyroManiac in the form of a request: a list of
  sort strings with the names of `request_field/1` (`"-brew_date,recipe.name"`
  gives `["-brewDate", "recipe.name"]`).
  """

  def sort(_resource, nil), do: nil
  def sort(_resource, ""), do: nil

  def sort(resource, sort) when is_binary(sort) do
    sort
    |> String.split(",", trim: true)
    |> Enum.map(fn item ->
      {prefix, rest} = split_prefix(String.trim(item))
      path = names(resource, String.split(rest, "."))

      if Enum.all?(path),
        do: prefix <> Enum.map_join(path, ".", &request_field/1),
        else: item
    end)
  end

  defp split_prefix("++" <> rest), do: {"++", rest}
  defp split_prefix("--" <> rest), do: {"--", rest}
  defp split_prefix("+" <> rest), do: {"", rest}
  defp split_prefix("-" <> rest), do: {"-", rest}
  defp split_prefix(rest), do: {"", rest}

  # The names of a path of strings, through the relationships of `resource`.
  defp names(_resource, []), do: []

  defp names(resource, [key | rest]) do
    name = to_name(resource, key)

    next =
      case name && kind(resource, name) do
        {:relationship, destination} -> destination
        _ -> nil
      end

    [name | names(next, rest)]
  end

  # The name of a field of `resource` from a string of the input. It is
  # found among the fields of the resource (its atom can be absent before
  # the module is loaded), never made into a new atom.
  defp to_name(_resource, key) when is_atom(key), do: key

  defp to_name(resource, key) when is_binary(key) do
    resource
    |> fields()
    |> Enum.find(&(Atom.to_string(&1) == key))
    |> Kernel.||(existing_atom(key))
  end

  defp fields(nil), do: []

  defp fields(resource) do
    if Ash.Resource.Info.resource?(resource),
      do: Enum.map(Ash.Resource.Info.fields(resource), & &1.name),
      else: []
  end

  defp existing_atom(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> nil
  end

  @doc "The client name of an input (an attribute or an argument) of an action."

  def input_name(resource, name), do: field(resource, name)
end
