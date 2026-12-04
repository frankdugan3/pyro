defmodule BreweryWeb.ShipmentPage do
  @moduledoc """
  A shipment: its approval actions, its form, and its lines, each saved by
  its own form (the separate-actions way of nested data).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Shipment, ShipmentLine}
  alias BreweryWeb.{BatchPage, ShipmentLineFields, ShipmentsPage}

  component :shipment_page do
    route "/shipments/:id"
    title("Shipment")
    description "A shipment, its approval and its lines."
    authorize_with(Shipment)

    template ~PYRO"""
    <div :get="shipment <- Shipment.read where id == {param(:id)}">
      <PageHeader title={shipment.number}>
        <:meta>
          <Badge>{text(shipment.status)}</Badge>
          <AvatarStack :presence={shipment} />
        </:meta>
        <:actions>
          <Button :run={submit(shipment)} :confirm="Submit the shipment for approval?" :shortcut="submit: S">Submit</Button>
          <Button :run={approve(shipment)} :confirm="Approve the shipment?">Approve</Button>
          <Button :run={reject(shipment)} :confirm="Reject the shipment?">Reject</Button>
          <Button :run={ship(shipment)} :confirm="Ship the shipment?">Ship</Button>
          <Button :run={deliver(shipment)} :confirm="Mark the shipment as delivered?">Delivered</Button>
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
      <Section title="Lines" :read="lines <- {shipment}.lines">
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
          :form-fragment={ShipmentLineFields}>Add a line</Button>
      </Section>
    </div>
    """
  end
end
