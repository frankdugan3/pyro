defmodule BreweryWeb.ShipmentPage do
  @moduledoc """
  A shipment: its approval actions, its form, and its tabs (kept in the
  URL): its lines, each saved by its own form (the separate-actions way of
  nested data), and its notes, the comments of the team on a timeline
  (`:comments` on a Timeline), which Comments opens in a drawer to write.
  The customer opens as a modal.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Shipment, ShipmentLine}

  alias BreweryWeb.{
    BatchPage,
    CustomerPage,
    ShipmentComments,
    ShipmentLineFields,
    ShipmentsPage
  }

  component :shipment_page do
    route "/shipments/:id"
    title("Shipment")
    description "A shipment, its approval, its lines and its notes."
    authorize_with(Shipment)

    template ~PYRO"""
    <div :get="shipment <- Shipment.read where id == {param(:id)}">
      <PageHeader title={shipment.number}>
        <:meta>
          <Badge>{text(shipment.status)}</Badge>
          <Link :to="CustomerPage(id: {shipment.customer.id})" :open="modal">{shipment.customer.name}</Link>
          <AvatarStack :presence={shipment} />
        </:meta>
        <:actions>
          <Button :run={submit(shipment)} :confirm="Submit the shipment for approval?" :shortcut="submit: S">Submit</Button>
          <Button :run={approve(shipment)} :confirm="Approve the shipment?">Approve</Button>
          <Button :run={reject(shipment)} :confirm="Reject the shipment?">Reject</Button>
          <Button :run={ship(shipment)} :confirm="Ship the shipment?">Ship</Button>
          <Button :run={deliver(shipment)} :confirm="Mark the shipment as delivered?">Delivered</Button>
          <Button :to="ShipmentComments(id: {shipment.id})" :open="drawer" :shortcut="comments: C">Comments</Button>
          <Button :to="ShipmentsPage">All shipments</Button>
        </:actions>
      </PageHeader>
      <Steps label="Approval" :workflow={shipment} />
      <form :form="update(shipment)" :draft={:recover}>
        <Row>
          <TextInput :field={:number} />
          <Combobox :field={:customer_id} />
        </Row>
        <Row>
          <DateInput :field={:ship_date} />
          <DateInput :field={:delivery_date} />
          <RadioGroup :field={:carrier} />
        </Row>
        <Textarea :field={:notes} />
        <Button type={:submit} variant={:solid}>Save</Button>
      </form>
      <Tabs label="The shipment" :url="tab">
        <Tab value="lines">Lines</Tab>
        <Tab value="notes">Notes</Tab>
        <:panel>
          <Section :if={tab == "lines"} title="Lines" :read="lines <- {shipment}.lines">
            <form :for={line <- lines} :form="update(line)" :draft={:guard} data-line={line.id}>
              <Row>
                <TextInput :field={:description} />
                <Link :if={line.batch != nil} :to="BatchPage(id: {line.batch.id})" :open="modal" data-part="batch">{line.batch.batch_number}</Link>
                <TextInput :field={:kegs} type={:number} />
                <TextInput :if={shipment.carrier != :pickup} :field={:cases} type={:number} />
                <Button type={:submit}>Save</Button>
                <IconButton :run={destroy(line)} :confirm="Remove the line?" icon="x" label="Remove the line" />
              </Row>
            </form>
            <Button :run={create(ShipmentLine, shipment_id: shipment.id)} :open="modal" :draft={:guard}
              :form-fragment={ShipmentLineFields} :shortcut="add_line: L">Add a line</Button>
          </Section>
          <div :if={tab == "notes"}>
            <Timeline label="Notes" :comments={{shipment, Brewery.Production.Comment}} />
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
