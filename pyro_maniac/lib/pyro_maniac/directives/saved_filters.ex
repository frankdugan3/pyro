defmodule PyroManiac.Directives.SavedFilters do
  @moduledoc """
  `:pm-saved-filters` saves the filters of a FilterBar under a name, in
  the browser or on the server.

      :pm-saved-filters="client"
      :pm-saved-filters={{:server, MyApp.FilterPreset}}

  The value is `"client"` (saved in the browser), or `{:server, Resource}`
  with a resource that has `PyroManiac.FilterPresets` (saved per user,
  shareable), whose actions are exposed over RPC. The FilterBar's
  `<:presets>` slot shows them (a PresetMenu).

  **Where:** a FilterBar with `:pm-bind`.

  **Example** (Brewery, `pages/batches_page.ex` and
  `pages/quality_tests_page.ex`):

      <FilterBar :pm-bind="f" :pm-saved-filters={{:server, FilterPreset}} :pm-search-counts>
      <FilterBar :pm-bind="f" :pm-saved-filters="client" :pm-search-counts>

  **Errors:** no `:pm-bind` filter on the component; a value that is
  neither; a resource without `PyroManiac.FilterPresets`; preset actions
  without RPC.

  **Runtime:** `presets.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"saved-filters",
    syntax: :value,
    on: [:component],
    group: :lists,
    host: [:bind],
    runtime: ["presets.ts"],
    doc:
      "Saved filters of a FilterBar with `:pm-bind`: `\"client\"` (in the browser) or `{{:server, MyApp.FilterPreset}}`."

  alias PyroManiac.Template.Ash.Lists

  import PyroManiac.Directive, only: [error: 2]

  @usage "`:pm-saved-filters` is `\"client\"`, or `{:server, Resource}` with the preset resource: `:pm-saved-filters={{:server, MyApp.FilterPreset}}`."

  @impl true
  def check(%Directive{} = d, node, env) do
    case mode(d.value) do
      {:ok, mode} ->
        d = %{d | value: mode}
        Lists.check_presets(d, Extension.put(node, d), env)

      :error ->
        {:error, [error(d, @usage)]}
    end
  end

  defp mode(%Expr{quoted: "client"}), do: {:ok, :client}

  defp mode(%Expr{quoted: {:server, module}})
       when is_atom(module) and module not in [nil, true, false],
       do: {:ok, {:server, module}}

  defp mode(mode) when mode == :client, do: {:ok, :client}
  defp mode({:server, _} = mode), do: {:ok, mode}
  defp mode({:server, _, _} = mode), do: {:ok, mode}
  defp mode(_value), do: :error

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
