defmodule BreweryWeb.ShipmentPage do
  @moduledoc """
  A shipment: its approval actions, its form, and its tabs (kept in the
  URL): its lines, each saved by its own form (the separate-actions way of
  nested data), and its notes, the comments of the team on a timeline
  (`:pm-comments` on a Timeline), which Comments opens in a drawer to write.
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
    <div :pm-get="shipment <- Shipment.read where id == {param(:id)}">
      <PageHeader title={shipment.number}>
        <:meta>
          <Badge>{pm_text(shipment.status)}</Badge>
          <Link :pm-to="CustomerPage(id: {shipment.customer.id})" :pm-open-in="modal">{shipment.customer.name}</Link>
          <AvatarStack :pm-presence={shipment} />
        </:meta>
        <:actions>
          <Button :pm-run={submit(shipment)} :pm-confirm="Submit the shipment for approval?" :shortcut="submit: S">Submit</Button>
          <Button :pm-run={approve(shipment)} :pm-confirm="Approve the shipment?">Approve</Button>
          <Button :pm-run={reject(shipment)} :pm-confirm="Reject the shipment?">Reject</Button>
          <Button :pm-run={ship(shipment)} :pm-confirm="Ship the shipment?">Ship</Button>
          <Button :pm-run={deliver(shipment)} :pm-confirm="Mark the shipment as delivered?">Delivered</Button>
          <Button :pm-to="ShipmentComments(id: {shipment.id})" :pm-open-in="drawer" :shortcut="comments: C">Comments</Button>
          <Button :pm-to="ShipmentsPage">All shipments</Button>
        </:actions>
      </PageHeader>
      <Steps label="Approval" :pm-workflow={shipment} />
      <Card title="The shipment" :pm-form={update(shipment)} :pm-draft="recover">
        <Row>
          <TextInput :pm-field={:number} />
          <Combobox :pm-field={:customer_id} />
        </Row>
        <Row>
          <DateInput :pm-field={:ship_date} />
          <DateInput :pm-field={:delivery_date} />
          <RadioGroup :pm-field={:carrier} />
        </Row>
        <Textarea :pm-field={:notes} />
      </Card>
      <Tabs label="The shipment" :pm-bind="tab">
        <Tab value="lines">Lines</Tab>
        <Tab value="notes">Notes</Tab>
        <:panel>
          <Section :if={tab == "lines"} title="Lines" :pm-read="lines <- {shipment}.lines">
            <form :for={line <- lines} :pm-form={update(line)} :pm-draft="guard" data-line={line.id}>
              <Row>
                <TextInput :pm-field={:description} />
                <Link :if={line.batch != nil} :pm-to="BatchPage(id: {line.batch.id})" :pm-open-in="modal" data-part="batch">{line.batch.batch_number}</Link>
                <TextInput :pm-field={:kegs} type={:number} />
                <TextInput :if={shipment.carrier != :pickup} :pm-field={:cases} type={:number} />
                <Button type={:submit}>Save</Button>
                <IconButton :pm-run={destroy(line)} :pm-confirm="Remove the line?" icon="x" label="Remove the line" />
              </Row>
            </form>
            <Button :pm-run={create(ShipmentLine, shipment_id: shipment.id)} :pm-open-in="modal" :pm-draft="guard"
              :pm-run-form={ShipmentLineFields} :shortcut="add_line: L">Add a line</Button>
          </Section>
          <div :if={tab == "notes"}>
            <Timeline label="Notes" :pm-comments={{shipment, Brewery.Production.Comment}} />
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
