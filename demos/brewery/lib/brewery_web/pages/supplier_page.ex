defmodule BreweryWeb.SupplierPage do
  @moduledoc """
  A supplier (from `mix pyro_maniac.gen.page`): how to reach it, its
  rating, and the ingredients that it sells, each with its stock; a
  delivery of an ingredient is received here (Receive, the ingredient's
  `receive`: the quantity and the lot). From the suppliers it opens as a
  modal; Edit opens the update form.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Supplier
  alias BreweryWeb.{IngredientsPage, SuppliersPage}

  component :supplier_page do
    route "/suppliers/:id"
    title("Supplier")
    description "A supplier and the ingredients that it sells."
    authorize_with(Supplier)

    template ~PYRO"""
    <div :get="supplier <- Supplier.read where id == {param(:id)}" :realtime="update replace, destroy remove">
      <PageHeader title={supplier.name}>
        <:meta>
          <Badge variant={if supplier.active, do: :success, else: :neutral}>{if supplier.active, do: "Active", else: "Inactive"}</Badge>
          <span :if={supplier.rating != nil} data-part="rating">Rating {supplier.rating} / 5</span>
          <AvatarStack :presence={supplier} />
        </:meta>
        <:actions>
          <Button :run={update(supplier)} :open="modal" variant={:solid} :shortcut="edit: E">Edit</Button>
          <Button :to="SuppliersPage">All suppliers</Button>
        </:actions>
      </PageHeader>
      <Value label="Code">{supplier.code}</Value>
      <Value label="Email">{supplier.contact_email}</Value>
      <Value label="Phone">{supplier.phone}</Value>
      <Value label="Country">{supplier.country}</Value>
      <p :if={supplier.notes != nil}>{supplier.notes}</p>
      <Section title="Ingredients">
        <DataTable label="Ingredients of the supplier" :realtime="update replace"
          :read="supplied <- {supplier}.ingredients sort name">
          <:col :field={:name} label="Ingredient" />
          <:col :field={:kind} />
          <:col :field={:stock_kg} label="Stock (kg)" :let={i}>
            {text(i.stock_kg)}
            <Badge :if={i.low_stock? == true} variant={:warning}>Low</Badge>
          </:col>
          <:col :field={:reorder_level_kg} label="Reorder at (kg)" />
          <:col :field={:lot_number} label="Lot" />
          <:row_actions :let={i}>
            <Button :run={receive(i)} :open="modal" size={:sm} icon="package">Receive</Button>
          </:row_actions>
        </DataTable>
        <Link :to="IngredientsPage with f.supplier_id == {supplier.id}">All {supplier.ingredient_count} ingredients</Link>
      </Section>
    </div>
    """
  end
end
