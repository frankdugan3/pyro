defmodule PyroManiac.Directives.CompareTo do
  @moduledoc """
  `:pm-compare-to` names the read of the previous period of a
  `:pm-aggregate`, measured in the same call; it fills the component's
  `previous` (a Metric's trend).

      :pm-compare-to={Resource.action}

  The value is a read action of the aggregate's resource, without
  arguments: the aggregate's `where` applies to it.

  **Where:** beside `:pm-aggregate`, on a component with a `previous`
  prop.

  **Example** (Brewery, `pages/reports_page.ex`):

      <Metric label="Batches brewed this month" icon="flask" trend_label="vs. last month"
        :pm-aggregate="month_batches <- count of Batch.this_month" :pm-compare-to={Batch.last_month}>

  **Errors:** no `:pm-aggregate` beside it; a read of another resource; a
  read with arguments; a component without `previous`.

  **Runtime:** `grouped.tsx`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"compare-to",
    on: [:component],
    group: :dashboards,
    host: [:aggregate],
    runtime: ["grouped.tsx"],
    doc:
      "The read of the previous period of a `:pm-aggregate`, measured in the same call; it fills the component's `previous` (a Metric's trend): `:pm-compare-to={Batch.last_month}`."

  alias PyroManiac.Template.Ash.{Grouped, Query, SolidGrouped}

  import PyroManiac.Directive, only: [error: 2]

  @usage "`:pm-compare-to` names a read of the aggregate's resource, without arguments: `:pm-compare-to={Batch.last_month}`."

  @impl true
  def check(d, node, env) do
    with {:ok, _query} <- query(d), do: Grouped.check_previous(d, node, env)
  end

  @impl true
  def solid(d, node, ctx), do: SolidGrouped.lower(d, node, ctx)

  @doc """
  The read that the directive names, as a query
  (`PyroManiac.Template.Ash.Query`) to check: `{:ok, %Query{}}` or
  `{:error, errors}`.
  """
  def query(%Directive{value: %Expr{quoted: {{:., _, [module, action]}, _, []}}} = d)
      when is_atom(module) and is_atom(action) do
    at = %{line: d.line, column: d.column}
    segments = module |> Module.split()

    {:ok,
     %Query{
       kind: :read,
       name: :previous,
       at: at,
       source: %{
         type: :action,
         alias: segments,
         module: module,
         action: action,
         args: [],
         at: at
       }
     }}
  end

  def query(d), do: {:error, [error(d, @usage)]}
end
