defmodule BreweryWeb.ShipmentsPage do
  @moduledoc """
  The shipments, the newest first, filtered by the filter bar (To approve
  and In transit, with their counts; the dashboard and Reports set the
  status or the carrier): each links to its shipment.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Shipment
  alias BreweryWeb.{NewShipmentPage, ShipmentPage}

  component :shipments_page do
    route "/shipments"
    title("Shipments")
    description "The orders on their way to the customers."
    authorize_with(Shipment)

    template ~PYRO"""
    <div>
      <PageHeader title="Shipments">
        <:meta><AvatarStack :presence={:page} /></:meta>
        <:actions>
          <Button :to="NewShipmentPage" variant={:solid} :shortcut="new_shipment: N">New shipment</Button>
        </:actions>
      </PageHeader>
      <FilterBar :as="f" :facets>
        <:search name="to_approve" label="To approve" :where="status == :awaiting_approval" />
        <:search name="in_transit" label="In transit" :where="status == :shipped" />
      </FilterBar>
      <DataTable label="Shipments" :read="shipments <- Shipment.read where {f} sort -number page 25">
        <:col :field={:number} :let={s} label="Shipment">
          <Link :to="ShipmentPage(id: {s.id})">{s.number}</Link>
          <AvatarStack :presence={s} />
        </:col>
        <:col :field={:customer} />
        <:col :field={:ship_date} />
        <:col :field={:carrier} />
        <:col :field={:status} />
      </DataTable>
    </div>
    """
  end
end
