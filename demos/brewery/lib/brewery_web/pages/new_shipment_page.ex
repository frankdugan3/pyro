defmodule BreweryWeb.NewShipmentPage do
  @moduledoc """
  A new shipment, with its lines: one create, whose managed argument
  `lines` takes the rows. A line has cases only when the carrier is not a
  pickup.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Shipment

  component :new_shipment_page do
    route "/shipments/new"
    title("New shipment")
    description "A shipment to a customer, with its lines."
    authorize_with(Shipment)

    template ~PYRO"""
    <div>
      <PageHeader title="New shipment" />
      <form :form="form <- create(Shipment)" :draft={:recover}>
        <Row>
          <TextInput :field={:number} autofocus />
          <Combobox :field={:customer_id} />
        </Row>
        <Row>
          <DateInput :field={:ship_date} />
          <DateInput :field={:delivery_date} />
          <RadioGroup :field={:carrier} />
        </Row>
        <Textarea :field={:notes} />
        <Section title="Lines">
          <div :inputs={line <- :lines} data-line>
            <Row>
              <TextInput :field={line[:description]} />
              <Combobox :field={line[:batch_id]} />
              <TextInput :field={line[:kegs]} type={:number} />
              <TextInput :if={form.carrier != :pickup} :field={line[:cases]} type={:number} />
              <IconButton :run={remove(line)} icon="x" label="Remove the line" />
            </Row>
          </div>
          <Button :run={add(:lines)} :shortcut="add_line: Mod+Enter">Add a line</Button>
        </Section>
        <Button type={:submit} variant={:solid}>Create the shipment</Button>
      </form>
    </div>
    """
  end
end
