defmodule BreweryWeb.ShipmentLineFields do
  @moduledoc "The inputs of a shipment's line: Add a line on a shipment's page."
  use BreweryWeb.UI, :component
  alias Brewery.Production.ShipmentLine

  component :shipment_line_fields do
    form_fragment(ShipmentLine, actions: [:create], as: :form)

    template ~PYRO"""
    <div>
      <TextInput :pm-field={:description} />
      <Combobox :pm-field={:batch_id} />
      <Row>
        <TextInput :pm-field={:kegs} type={:number} />
        <TextInput :pm-field={:cases} type={:number} />
      </Row>
    </div>
    """
  end
end
