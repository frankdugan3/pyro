defmodule BreweryWeb.ShipmentComments do
  @moduledoc """
  The comments of a shipment, in a drawer next to the shipment: what the
  sales team and the drivers agree on (a dock, a time, a missing keg),
  with mentions. The thread follows the new comments of others.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Shipment

  # A route of its own, so a layer of it survives a reload; it opens as a
  # drawer from its links.
  component :shipment_comments do
    route "/shipments/:id/comments"
    title("Comments")
    description "The comments on a shipment."
    authorize_with(Shipment)

    template ~PYRO"""
    <div :pm-get="shipment <- Shipment.read where id == {param(:id)}">
      <PageHeader title={"Comments on " <> shipment.number} />
      <Comments label={"Comments on " <> shipment.number} :pm-comments={{shipment, Brewery.Production.Comment}} />
    </div>
    """
  end
end
