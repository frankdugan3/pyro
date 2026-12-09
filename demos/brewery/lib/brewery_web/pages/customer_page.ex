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
    <div :pm-get="customer <- Customer.read where id == {param(:id)}" :pm-realtime="update replace, destroy remove">
      <PageHeader title={customer.name}>
        <:meta>
          <Badge>{pm_text(customer.kind)}</Badge>
          <span :if={customer.city != nil} data-part="city">{customer.city}</span>
          <AvatarStack :pm-presence={customer} />
        </:meta>
        <:actions>
          <Button :pm-to="CustomersPage">All customers</Button>
        </:actions>
      </PageHeader>
      <Card title="The customer" :pm-form={update(customer)} :pm-draft="recover">
        <FormGrid label="The customer">
          <TextInput :pm-field={:name} />
          <Select :pm-field={:kind} />
          <TextInput :pm-field={:city} />
          <TextInput :pm-field={:country} />
          <TextInput :pm-field={:email} />
          <TextInput :pm-field={:phone} />
          <TextInput :pm-field={:credit_limit} type="number" />
          <Switch :pm-field={:active} />
        </FormGrid>
      </Card>
      <Section title="Latest shipments">
        <DataTable label="Shipments of the customer"
          :pm-read="orders <- {customer}.shipments sort -ship_date limit 10">
          <:col :pm-column={:number} label="Shipment" :let={s}>
            <Link :pm-to="ShipmentPage(id: {s.id})">{s.number}</Link>
          </:col>
          <:col :pm-column={:ship_date} />
          <:col :pm-column={:carrier} />
          <:col :pm-column={:status} :let={s}><Badge :if={s.status_tone != nil} variant={s.status_tone}>{pm_text(s.status)}</Badge></:col>
        </DataTable>
        <Link :pm-to="ShipmentsPage with f.customer_id == {customer.id}">All {customer.shipment_count} shipments</Link>
      </Section>
    </div>
    """
  end
end
