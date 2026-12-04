defmodule BreweryWeb.ShipmentLineFields do
  @moduledoc "The inputs of a shipment's line: Add a line on a shipment's page."
  use BreweryWeb.UI, :component
  alias Brewery.Production.ShipmentLine

  component :shipment_line_fields do
    form_fragment(ShipmentLine, actions: [:create], as: :form)

    template ~PYRO"""
    <div>
      <TextInput :field={:description} />
      <Combobox :field={:batch_id} />
      <Row>
        <TextInput :field={:kegs} type={:number} />
        <TextInput :field={:cases} type={:number} />
      </Row>
    </div>
    """
  end
end
