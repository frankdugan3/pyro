defmodule PyroManiac.Directives.Where do
  @moduledoc """
  `:pm-where` is the condition of a quick search of a FilterBar.

      :pm-where="condition"

  The value is one condition of a query's `where`, joined by `and` and
  `or` (`PyroManiac.Template.Ash.WhereSyntax`); `{input}` is the search's
  input (`{input.from}` and `{input.to}` for a range).

  **Where:** a `<:search>` entry of a FilterBar with `:pm-bind`.

  **Example** (Brewery, `pages/batches_page.ex`):

      <:search name="by_number" label="Batch number" placeholder="B-1042"
        :pm-where="contains(batch_number, {input})" />
      <:search name="late" label="Late" :pm-where="late? == true" />

  **Errors:** a FilterBar without `:pm-bind`; a field or a function
  outside the resource's `expose`; an input of the wrong type.

  **Runtime:** `list.ts` (the filter of the search).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :where,
    syntax: PyroManiac.Template.Ash.WhereSyntax,
    on: [:slot_entry],
    group: :lists,
    host: [:bind],
    runtime: ["list.ts"],
    doc: "The condition of a search: `:pm-where=\"contains(batch_number, {input})\"`."

  import PyroManiac.Directive, only: [error: 2, parent?: 2]

  @impl true
  def check(%Directive{value: %{condition: _}}, node, _env), do: {:ok, node}

  def check(%Directive{} = d, node, env) do
    if parent?(env, :bind),
      do: {:ok, node},
      else:
        {:error,
         [
           error(
             d,
             "A search's `:pm-where` belongs to an entry of a FilterBar with `:pm-bind`: `<FilterBar :pm-bind=\"f\"><:search name=\"late\" label=\"Late\" :pm-where=\"late? == true\" /></FilterBar>`."
           )
         ]}
  end

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
