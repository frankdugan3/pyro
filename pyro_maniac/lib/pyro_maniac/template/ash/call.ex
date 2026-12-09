defmodule PyroManiac.Template.Ash.Call do
  @moduledoc """
  `:pm-call` in `~PYRO` (`PyroManiac.Template.Ash`): the result of a generic
  action of the app, bound in the whole template.

      <div :pm-call="stats <- Batch.stats">
        <Metric label="Late" value={stats.late} />
      </div>

  The action is exposed (`expose :stats`) and has an RPC action; it runs
  through RPC with the actor's scope, as any action of the page. Its
  arguments are given as a read's (`Batch.stats(days: {d})`); the call
  waits for a value that may be nil. The name has the type of the
  action's result, nil until the call answers (`:if={stats != nil}`): a
  number, a string, a boolean, a date (as text), an enum, a map with
  `fields` constraints, or a list of these. The call runs again when the
  resource of the action changes (its realtime, on the page's channel).

  This is the escape of the caps of grouped numbers (`:pm-aggregate`, a
  chart's or a pivot's `:pm-read`): numbers that `PyroManiac.Aggregate` does
  not compute, the app computes in a generic action.
  """

  alias Pyro.Template.{Directive, Extension}
  alias PyroManiac.Template.Ash.{Check, Query, Schema}

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  @doc "Checks `:pm-call`: an exposed generic action whose result a template can read."
  def check(%Directive{value: %Query{kind: :call} = q} = d, node, env) do
    with {:ok, q} <- Check.call(q, env),
         {:ok, _type} <- result_type(d, q.resolved) do
      {:ok, Extension.put(node, %{d | value: q})}
    end
  end

  def check(d, _node, _env), do: {:error, [err(d, "`:pm-call` is `n <- Batch.stats`.")]}

  @doc """
  The type of the name of a `:pm-call` in the template (the action's result,
  nil until the call answers), or nil when the action is not found.
  """
  def binding_type(%Query{kind: :call, source: %{type: :action} = s}) do
    with {:ok, resource} <- Schema.resource(s.module, s.alias),
         %{type: :action, returns: returns} = action when not is_nil(returns) <-
           Ash.Resource.Info.action(resource, s.action),
         type when not is_nil(type) <- type(returns, action.constraints || []) do
      {:optional, type}
    else
      _ -> nil
    end
  end

  def binding_type(_query), do: nil

  defp result_type(d, %{resource: resource, action: action, returns: returns} = resolved) do
    case type(returns, resolved.constraints) do
      nil ->
        {:error,
         [
           err(
             d,
             "`:pm-call` binds the result of `#{action}` of #{Schema.short(resource)}, which a template cannot read: return a number, a string, a boolean, a date, an enum, a map with `fields` constraints (`constraints fields: [late: [type: :integer]]`), or a list of these."
           )
         ]}

      type ->
        {:ok, type}
    end
  end

  # The template type of an action's result.
  @doc false
  def type(type, constraints) do
    type = Ash.Type.get_type(type)

    case type do
      {:array, inner} ->
        case type(inner, Keyword.get(constraints, :items, [])) do
          nil -> nil
          t -> {:list, t}
        end

      map when map in [Ash.Type.Map, Ash.Type.Struct] ->
        map_type(constraints[:fields])

      other ->
        PyroManiac.Types.type(other, constraints)
    end
  end

  defp map_type([_ | _] = fields) do
    typed =
      Enum.map(fields, fn {name, opts} ->
        {name, type(opts[:type], opts[:constraints] || []), Keyword.get(opts, :allow_nil?, true)}
      end)

    if Enum.all?(typed, &elem(&1, 1)),
      do:
        {:map,
         Enum.map(typed, fn
           {name, t, true} -> {name, {:optional, t}}
           {name, t, false} -> {name, t}
         end)},
      else: nil
  end

  defp map_type(_fields), do: nil

  @doc """
  The `fields` of the RPC call of an action's result (AshTypescript selects
  the fields of a map): `["late", "volume"]`, nested for a map in a map;
  nil for a result without fields.
  """
  def fields(type, constraints) do
    case Ash.Type.get_type(type) do
      {:array, inner} ->
        fields(inner, Keyword.get(constraints, :items, []))

      map when map in [Ash.Type.Map, Ash.Type.Struct] ->
        Enum.map(constraints[:fields] || [], &field_selection/1)

      _ ->
        nil
    end
  end

  defp field_selection({name, opts}) do
    client = Schema.client_name(name)

    case fields(opts[:type], opts[:constraints] || []) do
      nil -> client
      inner -> %{client => inner}
    end
  end
end
