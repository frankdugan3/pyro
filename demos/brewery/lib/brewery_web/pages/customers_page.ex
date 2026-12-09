defmodule BreweryWeb.CustomersPage do
  @moduledoc """
  The taprooms, restaurants, shops and distributors that buy the beer
  (from `mix pyro_maniac.gen.page`), by name: found by their name or
  their kind (with its counts), sorted by the headers, with their
  shipments counted. Each opens as a modal (`BreweryWeb.CustomerPage`);
  New customer opens the create form.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Customer
  alias BreweryWeb.CustomerPage

  component :customers_page do
    route "/customers"
    title("Customers")
    description "The taprooms, the restaurants, the shops and the distributors that buy the beer."
    authorize_with(Customer)

    template ~PYRO"""
    <div>
      <PageHeader title="Customers">
        <:meta><AvatarStack :presence={:page} /></:meta>
        <:actions>
          <Button :run={create(Customer)} :open="modal" variant={:solid} :shortcut="new_customer: N">New customer</Button>
        </:actions>
      </PageHeader>
      <FilterBar :as="f" :facets>
        <:search name="by_name" label="Customer name" placeholder="Taps" :where="contains(name, {input})" />
        <:search name="distributors" label="Distributors" :where="kind == :distributor" />
      </FilterBar>
      <DataTable label="Customers" :as="table"
        :read="customers <- Customer.read where {f} sort {table.sort}, name page 25"
        :realtime="create prepend, update replace, destroy remove">
        <:col :field={:name} :let={c} label="Customer" :show="always">
          <Link :to="CustomerPage(id: {c.id})" :open="modal">{c.name}</Link>
          <AvatarStack :presence={c} />
        </:col>
        <:col :field={:kind} />
        <:col :field={:city} />
        <:col :field={:country} />
        <:col :field={:shipment_count} label="Shipments" />
        <:col :field={:credit_limit} label="Credit limit" :show="optional" />
        <:col :field={:email} :show="optional" />
        <:col :field={:phone} :show="optional" />
        <:row_actions :let={c}>
          <Menu label={"Actions for " <> c.name} icon_only size={:sm}>
            <MenuItem value="edit" icon="edit" :run={update(c)} :open="modal">Edit</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
