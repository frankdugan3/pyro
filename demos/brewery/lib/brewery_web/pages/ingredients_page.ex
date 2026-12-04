defmodule BreweryWeb.IngredientsPage do
  @moduledoc """
  The ingredients in stock, by name, filtered by the filter bar (Low stock,
  with its count; Reports' stock by kind sets the kind): New ingredient opens the create form,
  Import CSV creates ingredients from a file of stock, and Export downloads
  the list as CSV or Excel.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Ingredient

  component :ingredients_page do
    route "/ingredients"
    title("Ingredients")
    description "The ingredients in stock: import them from a CSV file, and export them."
    authorize_with(Ingredient)

    template ~PYRO"""
    <div>
      <PageHeader title="Ingredients">
        <:meta><AvatarStack :presence={:page} /></:meta>
        <:actions>
          <IconButton :run={export(ingredients, :csv)} icon="download" extra_icon="file-csv"
            label="Export CSV" tip variant={:outline} :shortcut="export_csv: E" />
          <IconButton :run={export(ingredients, :xlsx)} icon="download" extra_icon="file-spreadsheet"
            label="Export Excel" tip variant={:outline} />
          <Button :run={import(create, ingredients)} icon="upload" :shortcut="import_csv: I">Import CSV</Button>
          <Button :run={create(Ingredient)} :open="modal" variant={:solid} :shortcut="new_ingredient: N">New ingredient</Button>
        </:actions>
      </PageHeader>
      <FilterBar :as="f" :facets>
        <:search name="low" label="Low stock" :where="low_stock? == true" />
      </FilterBar>
      <DataTable label="Ingredients" :read="ingredients <- Ingredient.read where {f} sort name page 25">
        <:col :field={:name} label="Ingredient" />
        <:col :field={:kind} />
        <:col :field={:stock_kg} label="Stock (kg)" summary={:sum} />
        <:col :field={:reorder_level_kg} label="Reorder at (kg)" />
        <:col :field={:supplier} />
      </DataTable>
    </div>
    """
  end
end
