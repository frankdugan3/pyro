defmodule PyroManiac.Directives.SearchCounts do
  @moduledoc """
  `:pm-search-counts` counts the records of each quick search of a
  FilterBar, beside its label, over the read that takes its filter.

      :pm-search-counts

  A flag.

  **Where:** a FilterBar with `:pm-bind` whose filter a read takes.

  **Example** (Brewery, `pages/batches_page.ex`):

      <FilterBar :pm-bind="f" :pm-saved-filters={{:server, FilterPreset}} :pm-search-counts>

  **Errors:** no `:pm-bind` filter on the component; no read that takes
  the filter; a read whose resource cannot aggregate.

  **Runtime:** a grouped count (`grouped.tsx`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"search-counts",
    syntax: :flag,
    on: [:component],
    group: :lists,
    host: [:bind],
    runtime: ["grouped.tsx"],
    doc:
      "Counts the records of each quick search of a FilterBar with `:pm-bind`, beside it, over the read that takes its filter: `<FilterBar :pm-bind=\"f\" :pm-search-counts>`."

  alias PyroManiac.Template.Ash.{Lists, SolidLists}

  @impl true
  def check(d, node, env), do: Lists.check_facets(d, node, env)

  @impl true
  def solid(d, node, ctx) do
    ctx = Map.put(ctx, :lists, SolidLists.info(ctx))
    SolidLists.lower_facets(d, node, ctx)
  end
end
