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
      <form :pm-form={form <- create(Shipment)} :pm-draft="recover">
        <Row>
          <TextInput :pm-field={:number} autofocus />
          <Combobox :pm-field={:customer_id} />
        </Row>
        <Row>
          <DateInput :pm-field={:ship_date} />
          <DateInput :pm-field={:delivery_date} />
          <RadioGroup :pm-field={:carrier} />
        </Row>
        <Textarea :pm-field={:notes} />
        <Section title="Lines">
          <div :pm-each-input={line <- :lines} data-line>
            <Row>
              <TextInput :pm-field={line[:description]} />
              <Combobox :pm-field={line[:batch_id]} />
              <TextInput :pm-field={line[:kegs]} type={:number} />
              <TextInput :if={form.carrier != :pickup} :pm-field={line[:cases]} type={:number} />
              <IconButton :pm-run={remove(line)} icon="x" label="Remove the line" />
            </Row>
          </div>
          <Button :pm-run={add(:lines)} :shortcut="add_line: Mod+Enter">Add a line</Button>
        </Section>
        <Button type={:submit} variant={:solid}>Create the shipment</Button>
      </form>
    </div>
    """
  end
end
