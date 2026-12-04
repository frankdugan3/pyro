defmodule PyroManiac.Aggregate.Rpc do
  @moduledoc """
  The generic action `pyro_maniac_aggregate_<read>` of an exposed read
  action (`PyroManiac.Resource.Expose`): the measures of
  `PyroManiac.Aggregate` over the read's query.

  The arguments:

  - `input` (optional): the arguments of the read action;
  - `filter` (optional): a filter input with the client's names (the filter
    of a read of `pyro-maniac-solid`), which become the server's;
  - `measures`: `[%{name:, kind:, field:, rows:, columns:, read:, period:,
    periods:, filter:}]`, with the server's names of the fields (`read`,
    optional: another read exposed with `aggregate? true`; `period` and
    `periods`, optional: the rows are the last days, weeks or months of a
    date; `filter`, optional: a filter of the measure alone, with the
    client's names).

  It gives `%{points: [%{measure:, row:, row_label:, column:,
  column_label:, value:}]}`, and runs with the scope of the call.
  """
  @moduledoc group: "PyroManiac"

  use Ash.Resource.Actions.Implementation

  @impl true
  def run(input, opts, context) do
    action = Keyword.fetch!(opts, :action)
    args = input.arguments
    resource = input.resource

    scope = [actor: context.actor, tenant: context.tenant, context: context.source_context || %{}]

    measures =
      Enum.map(args[:measures] || [], fn m ->
        %{
          name: m[:name],
          kind: m[:kind],
          field: underscore(m[:field]),
          rows: underscore(m[:rows]),
          columns: underscore(m[:columns]),
          read: underscore(m[:read]),
          period: m[:period],
          periods: m[:periods],
          filter: PyroManiac.Bulk.Rpc.server_names(present(m[:filter]), resource)
        }
      end)

    opts =
      scope ++
        [
          input: server_input(args[:input]),
          filter: PyroManiac.Bulk.Rpc.server_names(present(args[:filter]), resource)
        ]

    case PyroManiac.Aggregate.run(resource, action, measures, opts) do
      {:ok, points} ->
        {:ok, %{points: points}}

      {:error, message} when is_binary(message) ->
        {:error, Ash.Error.Changes.InvalidArgument.exception(field: :measures, message: message)}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc false
  def underscore(nil), do: nil
  def underscore(name), do: name |> to_string() |> Macro.underscore()

  @doc false
  def server_input(nil), do: %{}

  def server_input(input) when is_map(input),
    do: Map.new(input, fn {k, v} -> {underscore(k), v} end)

  defp present(map) when is_map(map) and map_size(map) > 0, do: map
  defp present(_value), do: nil
end
