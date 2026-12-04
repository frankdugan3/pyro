defmodule PyroManiac.Solid.Rpc do
  @moduledoc """
  The RPC endpoints of the Solid client: AshTypescript's `run_action/3`
  and `validate_action/3`, with what PyroManiac adds for `ash_localize`
  (`PyroManiac.Localize`):

    * a unit (a `%Localize.Unit{}`, as a unit type such as `:volume`
      loads it) goes to the client as its number in the base unit, a
      decimal string as AshTypescript sends a decimal, which the client
      formats with the unit that the template knows;
    * the messages of the errors are in the locale of the request's Ash
      context (`PyroManiac.Solid.Locale` puts it), through
      `AshLocalize.translate_error/2`, with their variables put in;
      validation runs the action's changeset directly, so its errors
      translate too.

  Without `ash_localize`, the results are AshTypescript's. In the app's
  RPC controller:

      def run(conn, params), do: json(conn, PyroManiac.Solid.Rpc.run_action(:my_app, conn, params))

      def validate(conn, params),
        do: json(conn, PyroManiac.Solid.Rpc.validate_action(:my_app, conn, params))
  """
  @moduledoc group: "PyroManiac"

  alias Ash.Resource.Info
  alias AshTypescript.Rpc.{ErrorBuilder, Errors, Pipeline}

  @doc """
  Runs an action (`AshTypescript.Rpc.run_action/3`), its result for the
  client. A filter on a unit takes its number as a decimal string, as the
  client has it (a unit type casts only numbers and quantities).
  """
  def run_action(otp_app, conn, params) do
    with true <- PyroManiac.Localize.available?(),
         {:ok, request} <- Pipeline.parse_request(otp_app, conn, params) do
      request = %{request | filter: unit_filter(request.filter, request.resource)}

      with {:ok, result} <- Pipeline.execute_ash_action(request),
           {:ok, processed} <- Pipeline.process_result(result, request) do
        Pipeline.format_output(%{success: true, data: processed}, request)
      else
        {:error, reason} ->
          Pipeline.format_output(%{
            success: false,
            errors: reason |> ErrorBuilder.build_error_response() |> List.wrap()
          })
      end
    else
      # Without ash_localize, or a request that does not parse: AshTypescript's answer.
      _ -> AshTypescript.Rpc.run_action(otp_app, conn, params)
    end
    |> present(locale(conn))
  end

  # The filter with the decimal strings of its unit fields as decimals,
  # through `and`, `or`, `not` and relationships. A field that has a client
  # name in `typescript field_names` (`low_stock?` is `isLowStock`) gets its
  # own name back: AshTypescript parses a filter's keys by the formatter
  # alone (`is_low_stock`).
  defp unit_filter(filter, resource) when is_map(filter) do
    Map.new(filter, fn {key, value} ->
      key = renamed(key, resource) || key
      {key, unit_condition(key, value, resource)}
    end)
  end

  defp unit_filter(filters, resource) when is_list(filters),
    do: Enum.map(filters, &unit_filter(&1, resource))

  defp unit_filter(filter, _resource), do: filter

  defp unit_condition(key, value, resource) when key in [:and, :or, :not, "and", "or", "not"],
    do: unit_filter(value, resource)

  defp unit_condition(key, value, resource) when is_atom(key) or is_binary(key) do
    case Info.field(resource, key) do
      %{destination: destination} -> unit_filter(value, destination)
      %{type: type, constraints: c} -> if unit?(type, c), do: decimals(value), else: value
      _ -> value
    end
  end

  defp unit_condition(_key, value, _resource), do: value

  # The field whose client name is `key` (formatted back by AshTypescript),
  # or nil.
  defp renamed(key, resource) when is_atom(key) or is_binary(key) do
    with true <- Info.resource?(resource),
         nil <- Info.field(resource, key),
         {:ok, names} <- AshTypescript.Resource.Info.typescript_field_names(resource) do
      key = to_string(key)

      Enum.find_value(names, fn {field, client} ->
        client = to_string(client)
        if key in [client, Macro.underscore(client)], do: field
      end)
    else
      _ -> nil
    end
  end

  defp renamed(_key, _resource), do: nil

  defp unit?(type, constraints),
    do: match?({:unit, _}, PyroManiac.Localize.meaning(type, constraints || []))

  defp decimals(value) when is_map(value), do: Map.new(value, fn {k, v} -> {k, decimals(v)} end)
  defp decimals(value) when is_list(value), do: Enum.map(value, &decimals/1)

  defp decimals(value) when is_binary(value) do
    case Decimal.parse(String.trim(value)) do
      {decimal, ""} -> decimal
      _ -> value
    end
  end

  defp decimals(value), do: value

  @doc """
  Validates an action's input, its result for the client. The request is
  parsed as `AshTypescript.Rpc.validate_action/3` parses it; the input is
  then validated with `Ash.Changeset` (`Ash.Query`, `Ash.ActionInput`)
  directly, not with an `AshPhoenix.Form`, so that the errors keep their
  variables and translate like the errors of `run_action/3`.
  """
  def validate_action(otp_app, conn, params) do
    case Pipeline.parse_request(otp_app, conn, params, validation_mode?: true) do
      {:ok, request} ->
        request
        |> validate()
        |> Pipeline.format_output(request)
        |> present(locale(conn))

      {:error, _reason} ->
        otp_app |> AshTypescript.Rpc.validate_action(conn, params) |> present(locale(conn))
    end
  end

  defp validate(%{action: action, resource: resource} = request) do
    opts = [actor: request.actor, tenant: request.tenant, context: request.context]

    subject =
      case action.type do
        :read ->
          {:ok, Ash.Query.for_read(resource, action.name, request.input, opts)}

        :create ->
          {:ok, Ash.Changeset.for_create(resource, action.name, request.input, opts)}

        :action ->
          {:ok, Ash.ActionInput.for_action(resource, action.name, request.input, opts)}

        _update_or_destroy ->
          # The record through the RPC action's read action, as running it does.
          get_opts =
            if read = request.rpc_action.read_action,
              do: Keyword.put(opts, :action, read),
              else: opts

          with {:ok, record} <- Ash.get(resource, request.identity, get_opts) do
            {:ok, Ash.Changeset.for_action(record, action.name, request.input, opts)}
          end
      end

    case subject do
      {:ok, %{errors: []}} -> %{success: true}
      {:ok, %{errors: errors}} -> failure(errors, request)
      {:error, error} -> failure(error, request)
    end
  rescue
    error -> failure(error, request)
  end

  defp failure(errors, request) do
    %{
      success: false,
      errors:
        Errors.to_errors(
          errors,
          request.domain,
          request.resource,
          request.action.name,
          request.context
        )
    }
  end

  defp locale(conn), do: Map.get(Ash.PlugHelpers.get_context(conn) || %{}, :locale)

  @doc """
  A result of AshTypescript for the client: its units as numbers, its
  errors' messages in `locale` (without `ash_localize`, as they are).
  """
  def present(result, locale) when is_map(result) do
    if PyroManiac.Localize.available?() do
      Map.new(result, fn
        {key, errors} when key in ["errors", :errors] and is_list(errors) ->
          {key, Enum.map(errors, &translate(&1, locale))}

        {key, value} ->
          {key, units(value)}
      end)
    else
      result
    end
  end

  def present(result, _locale), do: result

  # A unit after AshTypescript's normalization: the fields of the
  # `%Localize.Unit{}` struct, its value already a string.
  defp units(%{name: name, parsed: parsed, value: value, usage: _, format_options: _} = map)
       when map_size(map) == 5 and is_binary(name) and is_tuple(parsed),
       do: value

  defp units(%{__struct__: _} = struct), do: PyroManiac.Localize.plain(struct)
  defp units(map) when is_map(map), do: Map.new(map, fn {k, v} -> {k, units(v)} end)
  defp units(list) when is_list(list), do: Enum.map(list, &units/1)
  defp units(value), do: value

  defp translate(%{} = error, locale) do
    {message_key, message} = fetch(error, "message")
    {vars_key, vars} = fetch(error, "vars")

    if is_binary(message) and locale do
      error
      |> Map.put(message_key, PyroManiac.Localize.translate_error({message, vars(vars)}, locale))
      |> Map.put(vars_key, %{})
    else
      error
    end
  end

  defp translate(error, _locale), do: error

  defp fetch(map, key) do
    atom = String.to_existing_atom(key)

    cond do
      Map.has_key?(map, key) -> {key, Map.get(map, key)}
      Map.has_key?(map, atom) -> {atom, Map.get(map, atom)}
      true -> {key, nil}
    end
  end

  defp vars(vars) when is_map(vars), do: Enum.map(vars, fn {k, v} -> {to_string(k), v} end)
  defp vars(vars) when is_list(vars), do: vars
  defp vars(_vars), do: []
end
