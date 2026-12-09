defmodule BreweryWeb.IngredientsPage do
  @moduledoc """
  The ingredients in stock, by name, filtered by the filter bar (Low stock,
  with its count; Reports' stock by kind sets the kind): the table's first
  row adds an ingredient by its name, kind and stock; New ingredient opens the create form,
  Import CSV creates ingredients from a file of stock, and Export downloads
  the list as CSV or Excel. A row's Receive a delivery adds a delivery to
  the stock (the `receive` action: the quantity and the lot); its supplier
  opens as a modal.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Ingredient
  alias BreweryWeb.SupplierPage

  component :ingredients_page do
    route "/ingredients"
    title("Ingredients")
    description "The ingredients in stock: import them from a CSV file, and export them."
    authorize_with(Ingredient)

    template ~PYRO"""
    <div>
      <PageHeader title="Ingredients">
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <IconButton :pm-run={export(ingredients, :csv)} icon="download" extra_icon="file-csv"
            label="Export CSV" tip variant={:outline} :shortcut="export_csv: E" />
          <IconButton :pm-run={export(ingredients, :xlsx)} icon="download" extra_icon="file-spreadsheet"
            label="Export Excel" tip variant={:outline} />
          <Button :pm-run={import(create, ingredients)} icon="upload" :shortcut="import_csv: I">Import CSV</Button>
          <Button :pm-run={create(Ingredient)} :pm-open-in="modal" variant={:solid} :shortcut="new_ingredient: N">New ingredient</Button>
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-search-counts>
        <:search name="low" label="Low stock" :pm-where="low_stock? == true" />
      </FilterBar>
      <DataTable label="Ingredients" :pm-read="ingredients <- Ingredient.read where {f} sort name page 25">
        <:new_row>
          <form :pm-form={create(Ingredient)} data-part="new-ingredient">
            <Row>
              <TextInput :pm-field={:name} />
              <Select :pm-field={:kind} />
              <TextInput :pm-field={:stock_kg} type={:number} />
              <Button type={:submit} variant={:solid}>Add ingredient</Button>
            </Row>
          </form>
        </:new_row>
        <:col :pm-column={:name} label="Ingredient" />
        <:col :pm-column={:kind} />
        <:col :pm-column={:stock_kg} label="Stock (kg)" summary={:sum} />
        <:col :pm-column={:reorder_level_kg} label="Reorder at (kg)" />
        <:col :pm-column={:supplier} :let={i}>
          <Link :if={i.supplier != nil} :pm-to="SupplierPage(id: {i.supplier.id})" :pm-open-in="modal">{i.supplier.name}</Link>
        </:col>
        <:row_actions :let={i}>
          <Menu label={"Actions for " <> i.name} icon_only size={:sm}>
            <MenuItem value="receive" icon="package" :pm-run={receive(i)} :pm-open-in="modal">Receive a delivery</MenuItem>
            <MenuItem value="edit" icon="edit" :pm-run={update(i)} :pm-open-in="modal">Edit</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
