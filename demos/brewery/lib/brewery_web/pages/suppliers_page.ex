defmodule BreweryWeb.SuppliersPage do
  @moduledoc """
  The companies that sell the ingredients (from `mix
  pyro_maniac.gen.page`), by name: found by their name, or the active ones
  (with their counts), sorted by the headers, with their ingredients
  counted. Each opens as a modal (`BreweryWeb.SupplierPage`); New supplier
  opens the create form.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Supplier
  alias BreweryWeb.SupplierPage

  component :suppliers_page do
    route "/suppliers"
    title("Suppliers")
    description "The companies that sell the malts, the hops, the yeasts and the adjuncts."
    authorize_with(Supplier)

    template ~PYRO"""
    <div>
      <PageHeader title="Suppliers">
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <Button :pm-run={create(Supplier)} :pm-open-in="modal" variant={:solid} :shortcut="new_supplier: N">New supplier</Button>
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-search-counts>
        <:search name="by_name" label="Supplier name" placeholder="Malt" :pm-where="contains(name, {input})" />
        <:search name="active" label="Active" :pm-where="active == true" />
      </FilterBar>
      <DataTable label="Suppliers" :pm-bind="table"
        :pm-read="suppliers <- Supplier.read where {f} sort {table.sort}, name page 25"
        :pm-realtime="create prepend, update replace, destroy remove">
        <:col :pm-column={:name} :let={s} label="Supplier" :pm-visibility="always">
          <Link :pm-to="SupplierPage(id: {s.id})" :pm-open-in="modal">{s.name}</Link>
          <AvatarStack :pm-presence={s} />
        </:col>
        <:col :pm-column={:code} />
        <:col :pm-column={:country} />
        <:col :pm-column={:rating} :let={s}>
          <span :if={s.rating != nil}>{s.rating} / 5</span>
        </:col>
        <:col :pm-column={:ingredient_count} label="Ingredients" />
        <:col :pm-column={:contact_email} label="Email" :pm-visibility="optional" />
        <:col :pm-column={:phone} :pm-visibility="optional" />
        <:col :pm-column={:active} :let={s} :pm-visibility="optional">
          <Badge variant={if s.active, do: :success, else: :neutral}>{if s.active, do: "Active", else: "Inactive"}</Badge>
        </:col>
        <:row_actions :let={s}>
          <Menu label={"Actions for " <> s.name} icon_only size={:sm}>
            <MenuItem value="edit" icon="edit" :pm-run={update(s)} :pm-open-in="modal">Edit</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
