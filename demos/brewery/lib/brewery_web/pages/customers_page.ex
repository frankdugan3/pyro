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
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <Button :pm-run={create(Customer)} :pm-open-in="modal" variant={:solid} :shortcut="new_customer: N">New customer</Button>
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-search-counts>
        <:search name="by_name" label="Customer name" placeholder="Taps" :pm-where="contains(name, {input})" />
        <:search name="distributors" label="Distributors" :pm-where="kind == :distributor" />
      </FilterBar>
      <DataTable label="Customers" :pm-bind="table"
        :pm-read="customers <- Customer.read where {f} sort {table.sort}, name page 25"
        :pm-realtime="create prepend, update replace, destroy remove">
        <:col :pm-column={:name} :let={c} label="Customer" :pm-visibility="always">
          <Link :pm-to="CustomerPage(id: {c.id})" :pm-open-in="modal">{c.name}</Link>
          <AvatarStack :pm-presence={c} />
        </:col>
        <:col :pm-column={:kind} />
        <:col :pm-column={:city} />
        <:col :pm-column={:country} />
        <:col :pm-column={:shipment_count} label="Shipments" />
        <:col :pm-column={:credit_limit} label="Credit limit" :pm-visibility="optional" />
        <:col :pm-column={:email} :pm-visibility="optional" />
        <:col :pm-column={:phone} :pm-visibility="optional" />
        <:row_actions :let={c}>
          <Menu label={"Actions for " <> c.name} icon_only size={:sm}>
            <MenuItem value="edit" icon="edit" :pm-run={update(c)} :pm-open-in="modal">Edit</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
