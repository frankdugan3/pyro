defmodule PyroManiac.Bulk.Rpc do
  @moduledoc """
  The generic actions that run an action in bulk over RPC (AshTypescript):
  for each action exposed with `bulk? true` on a resource with
  `AshTypescript.Resource`, `pyro_maniac_bulk_<action>` runs it
  (`PyroManiac.Bulk.run/4`) and `pyro_maniac_bulk_<action>_confirm` gives
  the number of records of the selection (`PyroManiac.Bulk.confirm/4`).
  Refer to `PyroManiac.Resource.Expose`.

  The arguments:

  - `read_action` (optional): the read action of the selection, an exposed
    read action of the resource. Default: the primary read action.
  - `selection`: `ids` (the selected records), or the list that the records
    match: `filter` (the filter of `PyroManiac.ListState`) and `extra` (a
    filter input of the renderer, such as the filter of a read of
    `pyro-maniac-solid`, whose client names, `batchNumber` and `notEq`,
    become the server's, `batch_number` and `not_eq`).
  - `input`: the inputs of the action (only when it has inputs); restricted
    to its public inputs.

  The run gives `%{total:, ok:, rolled_back:, errors: [%{id:, message:}]}`,
  the confirmation `%{total:, messages: [%{message:, count:}]}`.

  The run uses the scope of the call (the actor, the tenant, and the
  context), and Ash's default bulk options of `PyroManiac.Bulk`.
  """
  @moduledoc group: "PyroManiac"

  use Ash.Resource.Actions.Implementation

  require Logger

  alias PyroManiac.{Bulk, ListState}

  @impl true
  def run(input, opts, context) do
    action = Keyword.fetch!(opts, :action)
    mode = Keyword.fetch!(opts, :mode)
    scope = [actor: context.actor, tenant: context.tenant, context: context.source_context || %{}]
    args = input.arguments

    with {:ok, read_action} <- read_action(input.resource, args[:read_action]),
         {:ok, selection} <- selection(args[:selection], input.resource) do
      bulk_opts = scope ++ [inputs: args[:input] || %{}, read_action: read_action]

      case mode do
        :run ->
          input.resource
          |> Bulk.run(action, selection, bulk_opts)
          |> run_result(locale(context))

        :confirm ->
          input.resource |> Bulk.confirm(action, selection, bulk_opts) |> confirm_result()
      end
    end
  end

  defp read_action(_resource, nil), do: {:ok, nil}

  defp read_action(resource, name) when is_binary(name) do
    resource
    |> PyroManiac.Resource.Info.exposed()
    |> Enum.find_value(fn %{name: exposed} ->
      with true <- Atom.to_string(exposed) == name,
           %{type: :read} <- Ash.Resource.Info.action(resource, exposed) do
        exposed
      else
        _ -> nil
      end
    end)
    |> case do
      nil -> invalid(:read_action, "no exposed read action #{inspect(name)}")
      exposed -> {:ok, exposed}
    end
  end

  defp read_action(_resource, _name), do: invalid(:read_action, "is not a string")

  defp selection(%{ids: ids}, _resource) when is_list(ids), do: {:ok, %{ids: ids}}

  defp selection(%{} = selection, resource) do
    state = %ListState{filter: present(selection[:filter])}
    extra = selection[:extra] |> present() |> server_names(resource)

    {:ok, %{list: state, extra: extra}}
  end

  defp selection(_selection, _resource), do: invalid(:selection, "is required")

  @doc false
  # A filter input with the client's names (AshTypescript's): each field,
  # relationship and operator by its server name.
  def server_names(nil, _resource), do: nil

  def server_names(filter, resource) when is_map(filter) do
    names = client_names(resource)

    Map.new(filter, fn {key, value} ->
      key = to_string(key)

      case Map.get(names, key) do
        {name, destination} -> {name, server_names(value, destination)}
        name when is_binary(name) -> {name, server_names(value, resource)}
        nil -> {Macro.underscore(key), server_names(value, resource)}
      end
    end)
  end

  def server_names(list, resource) when is_list(list),
    do: Enum.map(list, &server_names(&1, resource))

  def server_names(value, _resource), do: value

  defp client_names(resource) do
    if Ash.Resource.Info.resource?(resource) do
      fields =
        for f <-
              Ash.Resource.Info.public_attributes(resource) ++
                Ash.Resource.Info.public_calculations(resource) ++
                Ash.Resource.Info.public_aggregates(resource),
            into: %{},
            do: {PyroManiac.Template.Ash.Schema.client(resource, f.name), Atom.to_string(f.name)}

      relationships =
        for r <- Ash.Resource.Info.public_relationships(resource),
            into: %{},
            do:
              {PyroManiac.Template.Ash.Schema.client(resource, r.name),
               {Atom.to_string(r.name), r.destination}}

      Map.merge(fields, relationships)
    else
      %{}
    end
  end

  defp present(map) when is_map(map) and map_size(map) > 0, do: map
  defp present(_value), do: nil

  # The locale of the call (its Ash context), for the error messages.
  defp locale(context), do: Map.get(context.source_context || %{}, :locale)

  defp run_result({:ok, result}, locale) do
    {:ok,
     %{
       total: result.total,
       ok: result.ok,
       rolled_back: result.rolled_back?,
       errors:
         Enum.map(result.errors, fn %{id: id, error: error} ->
           %{id: id && to_string(id), message: error_message(error, locale)}
         end)
     }}
  end

  defp run_result({:error, message}, _locale), do: invalid(:selection, message)

  defp confirm_result({:ok, result}) do
    {:ok, %{total: result.total, messages: result.messages}}
  end

  defp confirm_result({:error, message}), do: invalid(:selection, message)

  defp invalid(field, message) do
    {:error, Ash.Error.Changes.InvalidArgument.exception(field: field, message: message)}
  end

  @doc """
  The message of an error of a record for a client: the messages of an
  invalid input (without the bread crumbs of Ash), or "You cannot do this."
  for a forbidden action. Any other error (a bug, the database) is logged,
  and the client gets "The action failed." and no detail of the server.
  Both texts are messages (`PyroManiac.Gettext.t/2`), in the locale of the
  process. With `locale` (the Ash context's `:locale`) and `ash_localize`,
  an invalid input's messages are in that locale
  (`PyroManiac.Localize.translate_error/2`).

      iex> PyroManiac.Bulk.Rpc.error_message(Ash.Error.Forbidden.exception([]))
      "You cannot do this."
  """

  def error_message(error, locale \\ nil) do
    case Ash.Error.to_error_class(error) do
      %Ash.Error.Invalid{errors: errors} ->
        errors |> Enum.map(&clean_message(&1, locale)) |> Enum.uniq() |> Enum.join(" ")

      %Ash.Error.Forbidden{} ->
        PyroManiac.Gettext.t("You cannot do this.")

      other ->
        Logger.error("PyroManiac.Bulk: " <> Exception.format(:error, other))
        PyroManiac.Gettext.t("The action failed.")
    end
  end

  defp clean_message(%{message: message} = error, locale)
       when is_binary(message) and not is_nil(locale) do
    PyroManiac.Localize.translate_error(error, locale)
  end

  defp clean_message(error, _locale) do
    error
    |> Exception.message()
    |> String.replace(~r/\A\s*Bread Crumbs:\n(?:[ \t]+>.*\n)*\s*/, "")
    |> String.trim()
  end
end
