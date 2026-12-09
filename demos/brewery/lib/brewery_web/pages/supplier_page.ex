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
    <div :pm-get="supplier <- Supplier.read where id == {param(:id)}" :pm-realtime="update replace, destroy remove">
      <PageHeader title={supplier.name}>
        <:meta>
          <Badge variant={if supplier.active, do: :success, else: :neutral}>{if supplier.active, do: "Active", else: "Inactive"}</Badge>
          <span :if={supplier.rating != nil} data-part="rating">Rating {supplier.rating} / 5</span>
          <AvatarStack :pm-presence={supplier} />
        </:meta>
        <:actions>
          <Button :pm-to="SuppliersPage">All suppliers</Button>
        </:actions>
      </PageHeader>
      <Card title="The supplier" :pm-form={update(supplier)} :pm-draft="recover" :pm-edit-idle="30m">
        <FormGrid label="The supplier">
          <TextInput :pm-field={:name} />
          <TextInput :pm-field={:code} />
          <TextInput :pm-field={:contact_email} label="Email" />
          <TextInput :pm-field={:phone} />
          <TextInput :pm-field={:country} />
          <TextInput :pm-field={:rating} type="number" />
          <Switch :pm-field={:active} />
        </FormGrid>
        <Textarea :pm-field={:notes} />
      </Card>
      <Section title="Ingredients">
        <DataTable label="Ingredients of the supplier" :pm-realtime="update replace"
          :pm-read="supplied <- {supplier}.ingredients sort name">
          <:col :pm-column={:name} label="Ingredient" />
          <:col :pm-column={:kind} />
          <:col :pm-column={:stock_kg} label="Stock (kg)" :let={i}>
            {pm_text(i.stock_kg)}
            <Badge :if={i.low_stock? == true} variant={:warning}>Low</Badge>
          </:col>
          <:col :pm-column={:reorder_level_kg} label="Reorder at (kg)" />
          <:col :pm-column={:lot_number} label="Lot" />
          <:row_actions :let={i}>
            <Button :pm-run={receive(i)} :pm-open-in="modal" size={:sm} icon="package">Receive</Button>
          </:row_actions>
        </DataTable>
        <Link :pm-to="IngredientsPage with f.supplier_id == {supplier.id}">All {supplier.ingredient_count} ingredients</Link>
      </Section>
    </div>
    """
  end
end
