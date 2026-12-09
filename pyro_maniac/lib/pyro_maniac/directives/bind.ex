defmodule PyroManiac.Directives.Bind do
  @moduledoc """
  `:pm-bind` binds a component's values to a name in the whole template,
  kept in the URL.

      :pm-bind="name"

  The value is a name in lower case. What it binds depends on the
  component (`PyroManiac.Template.Ash.Lists.bind_kind/1`):

    * **list values** (`list_value` of a filter, a page, a sort, or a
      table's sort and columns): a FilterBar's filter, which a read takes
      in `where {f}`; a Pagination's page (`page {pager}`); a SortMenu's or
      a DataTable's sort (`sort {table.sort}`); a DataTable's columns and,
      with `:pm-selectable`, its selection (`table.selection`). The URL
      keeps them (`?f.late=true&table.sort=-brew_date`), and the
      DataTable's column layout is kept in the browser;
    * **a controlled value** (`list_value :selected`, a prop and the event
      that changes it): the tab of Tabs, a string in the template
      (`view == "board"`). Without a value in the URL it is the `value` of
      the component's first child. With several values, V and Shift+V
      switch them (`PyroManiac.Template.Ash.Commands`).

  **Where:** a component.

  **Companions:** `:pm-selectable` (a DataTable), `:pm-saved-filters` and
  `:pm-search-counts` (a FilterBar), `:pm-visibility` (a DataTable's
  columns), `:pm-where` (a FilterBar's searches).

  **Example** (Brewery, `pages/batches_page.ex`):

      <FilterBar :pm-bind="f" :pm-saved-filters={{:server, FilterPreset}} :pm-search-counts>
      <Tabs label="Views" :pm-bind="view">

  **Errors:** a component with neither list values nor a controlled
  value; a name that another `:pm-bind` of the template takes; a prop
  that the binding fills and the template also sets; a filter that no
  read takes.

  **Runtime:** `list.ts` (`createListValues`, the URL), `sort.ts`.

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :bind,
    syntax: PyroManiac.Template.Ash.BindSyntax,
    on: [:component],
    group: :lists,
    companions: [:selectable, :"saved-filters", :"search-counts", :visibility, :where],
    runtime: ["list.ts", "sort.ts"],
    doc:
      "Binds a component's values in the whole template, kept in the URL: a FilterBar's filter (`:pm-bind=\"f\"`), a DataTable's sort and columns, a page, or the tab of Tabs (`<Tabs :pm-bind=\"view\">`)."

  alias PyroManiac.Template.Ash.{Commands, Lists, Solid}

  @impl true
  def check(d, node, env), do: d |> Lists.check_bind(node, env) |> Commands.check(d, env)

  @impl true
  def solid(d, node, ctx), do: Solid.lower(d, node, ctx)

  @impl true
  def bound(:solid, d), do: Solid.bound(d)
  def bound(_target, _d), do: %{}
end
