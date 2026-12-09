defmodule BreweryWeb.CustomerPage do
  @moduledoc """
  A customer (from `mix pyro_maniac.gen.page`): how to reach it, its
  credit limit, and its latest shipments, each linking to its shipment,
  with a link to all of them. From the customers (and a shipment) it opens
  as a modal; Edit opens the update form.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Customer
  alias BreweryWeb.{CustomersPage, ShipmentPage, ShipmentsPage}

  component :customer_page do
    route "/customers/:id"
    title("Customer")
    description "A customer and its shipments."
    authorize_with(Customer)

    template ~PYRO"""
    <div :get="customer <- Customer.read where id == {param(:id)}" :realtime="update replace, destroy remove">
      <PageHeader title={customer.name}>
        <:meta>
          <Badge>{text(customer.kind)}</Badge>
          <span :if={customer.city != nil} data-part="city">{customer.city}</span>
          <AvatarStack :presence={customer} />
        </:meta>
        <:actions>
          <Button :run={update(customer)} :open="modal" variant={:solid} :shortcut="edit: E">Edit</Button>
          <Button :to="CustomersPage">All customers</Button>
        </:actions>
      </PageHeader>
      <Value label="Email">{customer.email}</Value>
      <Value label="Phone">{customer.phone}</Value>
      <Value label="Country">{customer.country}</Value>
      <Value label="Credit limit">{text(customer.credit_limit)}</Value>
      <Section title="Latest shipments">
        <DataTable label="Shipments of the customer"
          :read="orders <- {customer}.shipments sort -ship_date limit 10">
          <:col :field={:number} label="Shipment" :let={s}>
            <Link :to="ShipmentPage(id: {s.id})">{s.number}</Link>
          </:col>
          <:col :field={:ship_date} />
          <:col :field={:carrier} />
          <:col :field={:status} :let={s}><Badge :if={s.status_tone != nil} variant={s.status_tone}>{text(s.status)}</Badge></:col>
        </DataTable>
        <Link :to="ShipmentsPage with f.customer_id == {customer.id}">All {customer.shipment_count} shipments</Link>
      </Section>
    </div>
    """
  end
end
