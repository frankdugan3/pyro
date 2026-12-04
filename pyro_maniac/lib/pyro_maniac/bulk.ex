defmodule PyroManiac.Bulk do
  @moduledoc """
  Runs an update or destroy action of a resource on many records in one
  call: on the ids of the selected records, or on every record that the
  filter of a list matches ("select all matching").

  A renderer calls `confirm/4` before the run (when the action has a
  `confirm`), then `run/4`. Both read the selection with a read action of
  the resource (`read_action`, else the primary read action) and the scope
  of the user, so they see only the records that the user can read.

  - `confirm/4` reads the selection once and evaluates the `confirm`
    expression on each record: the distinct messages, each with its count,
    and the number of selected records. No message: the renderer runs the
    action at once.
  - `run/4` runs `Ash.bulk_update/4` or `Ash.bulk_destroy/4` with the
    scope and Ash's bulk options (`bulk_opts/1`), and gives the counts and
    the errors of the records. By default it uses the `:stream` strategy,
    so each record succeeds or fails alone (an atomic update of the query
    fails for all the records when one fails). A run that rolls back as a
    whole (`rolls_back_all?/2`) and has an error changed nothing:
    `rolled_back?` is true and `ok` is 0. A resource with the action in
    `realtime bulk` sends one `PyroManiac.Realtime.Bulk` message.

  The selection is `%{ids: [id]}`, `%{params: list_params}` (the URL
  params of the list, `PyroManiac.ListState.decode/1`: the filter `f` and
  the search `q`), or `%{list: %PyroManiac.ListState{}}` (its filter,
  search, and query inputs), with an optional `extra` filter input of the
  renderer. The filters are restricted to the surface of the read action
  (`PyroManiac.Surface`).

  The inputs of the action (the `inputs` option, string or atom keys) are
  restricted to its public inputs: the attributes that it accepts and its
  public arguments.

  A client over RPC (AshTypescript) runs a bulk action with the generic
  actions of `PyroManiac.Bulk.Rpc`; a server renderer calls this module.

  ## Options

  The scope of the user: `actor`, `tenant`, `context`. The others:

  - `read_action`: the read action of the selection. Default: the primary
    read action. A read action with a required argument is replaced by the
    primary read action.
  - `searches`: the searches of the list (`PyroManiac.ListState.search_filter/3`).
  - `inputs`: the inputs of the action.
  - `confirm` (`confirm/4`): a text, or an Ash expression of the record
    that gives a text (or `nil`), with the inputs as `^arg(...)`.
  - Ash's bulk options (`run/4`): `strategy` (default `[:stream]`),
    `transaction` (default `:batch`), `rollback_on_error?` (default
    `false`), `stop_on_error?` (default `false`), and `batch_size`.

  Ash runs the bulk options as written only when they fit:

  - a strategy without `:stream` needs an action that Ash can run
    atomically (no `require_atomic? false`), else Ash refuses it
    (`Ash.Error.Invalid.NoMatchingBulkStrategy`);
  - `rollback_on_error? true` needs a transaction (`transaction :all` or
    `:batch`) and a data layer with transactions: Ash rolls back only then;
  - `batch_size` needs a strategy with batches (`:atomic_batches` or
    `:stream`).
  """
  @moduledoc group: "PyroManiac"

  alias PyroManiac.{ListState, Surface}

  @doc """
  The query of a selection on the read action of the selection (refer to
  the moduledoc). Gives `{:ok, query}` or `{:error, reason}`.
  """

  def query(resource, selection, opts \\ []) do
    action = read_action(resource, opts[:read_action])
    query = Ash.Query.for_read(resource, action.name, %{}, scope(opts))

    case selection do
      %{ids: ids} when is_list(ids) ->
        [pk] = Ash.Resource.Info.primary_key(resource)
        {:ok, Ash.Query.filter_input(query, %{Atom.to_string(pk) => %{"in" => ids}})}

      %{params: params} when is_map(params) ->
        selection = selection |> Map.delete(:params) |> Map.put(:list, ListState.decode(params))
        query(resource, selection, opts)

      %{list: %ListState{} = state} ->
        query =
          ListState.query(query, %{state | sort: nil},
            searches: opts[:searches],
            action: action.name
          )

        {:ok, extra(query, resource, action.name, Map.get(selection, :extra))}

      _ ->
        {:error, "the selection is `ids`, `params`, or `list`"}
    end
  end

  defp extra(query, _resource, _action, extra) when extra in [nil, %{}], do: query

  defp extra(query, resource, action, extra) when is_map(extra) do
    case Surface.restrict_filter(resource, action, extra) do
      nil -> query
      filter -> Ash.Query.filter_input(query, filter)
    end
  end

  defp extra(query, _resource, _action, _extra), do: query

  # A read action that needs an argument reads the selection with the
  # primary read action.
  defp read_action(resource, name) do
    case name && Ash.Resource.Info.action(resource, name) do
      %{type: :read, arguments: arguments} = action ->
        if Enum.any?(arguments, &(not &1.allow_nil? and is_nil(&1.default))),
          do: Ash.Resource.Info.primary_action!(resource, :read),
          else: action

      _ ->
        Ash.Resource.Info.primary_action!(resource, :read)
    end
  end

  @doc """
  The confirmation of a bulk action on a selection: `{:ok, %{total:,
  messages: [%{message:, count:}]}}`. A text `confirm` gives one message for
  every record; an expression is evaluated on each record (one read of the
  selection), with the inputs as `^arg(...)`. No `confirm`: no message.
  """

  def confirm(resource, action, selection, opts \\ []) do
    inputs = inputs(resource, action, Keyword.get(opts, :inputs, %{}))

    with {:ok, query} <- query(resource, selection, opts) do
      {:ok, confirmation(opts[:confirm], query, inputs, opts)}
    end
  end

  defp confirmation(confirm, query, _inputs, opts) when confirm in [nil, false],
    do: %{total: count(query, opts), messages: []}

  defp confirmation(text, query, _inputs, opts) when is_binary(text) do
    total = count(query, opts)
    %{total: total, messages: [%{message: text, count: total}]}
  end

  defp confirmation(expression, query, inputs, opts) do
    records = read(query, confirm_loads(query.resource, expression), opts)

    messages =
      records
      |> Enum.map(&message(expression, &1, inputs, opts))
      |> Enum.reject(&is_nil/1)
      |> Enum.frequencies()
      |> Enum.map(fn {message, count} -> %{message: message, count: count} end)
      |> Enum.sort_by(&(-&1.count))

    %{total: length(records), messages: messages}
  end

  # The calculations and aggregates that the expression refers to.
  defp confirm_loads(resource, expression) do
    expression
    |> refs([])
    |> Enum.uniq()
    |> Enum.filter(fn name ->
      Ash.Resource.Info.calculation(resource, name) || Ash.Resource.Info.aggregate(resource, name)
    end)
  end

  defp refs(%Ash.Query.Ref{relationship_path: [], attribute: attribute}, acc),
    do: [ref_name(attribute) | acc]

  defp refs(%_{} = struct, acc), do: struct |> Map.from_struct() |> Map.values() |> refs(acc)
  defp refs(%{} = map, acc), do: map |> Map.values() |> refs(acc)
  defp refs(list, acc) when is_list(list), do: Enum.reduce(list, acc, &refs/2)
  defp refs(tuple, acc) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> refs(acc)
  defp refs(_other, acc), do: acc

  defp ref_name(%{name: name}), do: name
  defp ref_name(name), do: name

  defp message(expression, %resource{} = record, inputs, opts) do
    filled = Ash.Expr.fill_template(expression, actor: opts[:actor], args: inputs)

    case Ash.Expr.eval(filled,
           record: record,
           resource: resource,
           actor: opts[:actor],
           unknown_on_unknown_refs?: true
         ) do
      {:ok, nil} -> nil
      {:ok, value} when is_binary(value) -> value
      {:ok, value} -> PyroManiac.Presenter.present(value)
      _ -> nil
    end
  rescue
    _ -> nil
  end

  @doc """
  Runs a bulk action on a selection with the scope of the user: `{:ok,
  %{total:, ok:, errors: [%{id:, error:}], rolled_back?:}}` (`id` is `nil`
  for an error of the whole operation; `rolled_back?`: the run had an error
  and changed nothing), or `{:error, reason}`.
  """

  def run(resource, name, selection, opts \\ []) do
    action = Ash.Resource.Info.action(resource, name)
    input = inputs(resource, name, Keyword.get(opts, :inputs, %{}))

    with {:ok, query} <- query(resource, selection, opts),
         :ok <- runnable(action, name) do
      total = count(query, opts)
      result = bulk(action.type, query, name, input, opts)
      errors = Enum.map(result.errors || [], &%{id: error_id(&1), error: &1})
      rolled_back? = errors != [] and rolls_back_all?(resource, opts)

      ok =
        cond do
          rolled_back? -> 0
          is_list(result.records) -> length(result.records)
          true -> total - length(errors)
        end

      {:ok, %{total: total, ok: ok, errors: errors, rolled_back?: rolled_back?}}
    end
  end

  @doc """
  Whether an error of a run of the bulk action rolls back the whole run, so
  that a run with an error changes nothing: `transaction: :all` and
  `rollback_on_error?: true`, on a data layer with transactions.
  """

  def rolls_back_all?(resource, opts \\ []) do
    Keyword.get(opts, :transaction, :batch) == :all and
      Keyword.get(opts, :rollback_on_error?, false) and
      Ash.DataLayer.data_layer_can?(resource, :transact)
  end

  defp runnable(%{type: type}, _name) when type in [:update, :destroy], do: :ok

  defp runnable(_action, name),
    do: {:error, "#{inspect(name)} is not an update or destroy action"}

  defp bulk(:update, query, name, input, opts) do
    [pk] = Ash.Resource.Info.primary_key(query.resource)
    Ash.bulk_update(query, name, input, bulk_opts(opts) ++ [select: [pk]])
  end

  defp bulk(:destroy, query, name, input, opts) do
    Ash.bulk_destroy(query, name, input, bulk_opts(opts))
  end

  @doc """
  The options of `Ash.bulk_update/4` or `Ash.bulk_destroy/4`: Ash's bulk
  options (`strategy`, `transaction`, `rollback_on_error?`,
  `stop_on_error?`, `batch_size`, with the defaults of the moduledoc), and
  the scope of the user (`actor`, `tenant`, `context`).

      iex> PyroManiac.Bulk.bulk_opts([])[:strategy]
      [:stream]
  """

  def bulk_opts(opts \\ []) do
    scope(opts) ++
      [
        strategy: Keyword.get(opts, :strategy, [:stream]),
        transaction: Keyword.get(opts, :transaction, :batch),
        stop_on_error?: Keyword.get(opts, :stop_on_error?, false),
        rollback_on_error?: Keyword.get(opts, :rollback_on_error?, false),
        allow_stream_with: :full_read,
        return_errors?: true,
        return_records?: true,
        notify?: true
      ] ++ if(opts[:batch_size], do: [batch_size: opts[:batch_size]], else: [])
  end

  @doc """
  The public inputs of an action: the attributes that it accepts and its
  public arguments.
  """

  def input_names(resource, name) do
    case Ash.Resource.Info.action(resource, name) do
      nil ->
        []

      action ->
        (action.accept || []) ++
          for(argument <- action.arguments, Map.get(argument, :public?, true), do: argument.name)
    end
  end

  defp inputs(resource, name, inputs) do
    names = resource |> input_names(name) |> Map.new(&{Atom.to_string(&1), &1})

    Enum.reduce(inputs || %{}, %{}, fn {key, value}, acc ->
      case Map.fetch(names, to_string(key)) do
        {:ok, name} -> Map.put(acc, name, value)
        :error -> acc
      end
    end)
  end

  defp error_id(error) do
    case error do
      %{changeset: %Ash.Changeset{data: %resource{} = record}} ->
        case Ash.Resource.Info.primary_key(resource) do
          [pk] -> Map.get(record, pk)
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp count(query, opts) do
    case Ash.count(query, scope(opts)) do
      {:ok, count} -> count
      _ -> 0
    end
  end

  defp read(query, loads, opts) do
    query
    |> Ash.Query.load(loads)
    |> Ash.read!(scope(opts) ++ [page: false])
  end

  defp scope(opts) do
    [actor: opts[:actor], tenant: opts[:tenant], context: opts[:context] || %{}]
  end
end
