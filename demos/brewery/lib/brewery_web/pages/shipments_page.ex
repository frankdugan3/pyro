defmodule BreweryWeb.ShipmentsPage do
  @moduledoc """
  The shipments, the newest first, filtered by the filter bar (To approve
  and In transit, with their counts; the dashboard and Reports set the
  status or the carrier): each links to its shipment, and opens into its
  lines (the open rows are in the URL: `?table[open]=...`).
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
      <DataTable label="Shipments" :as="table" :read="shipments <- Shipment.read where {f} sort -number page 25">
        <:col :field={:number} :let={s} label="Shipment">
          <Link :to="ShipmentPage(id: {s.id})">{s.number}</Link>
          <AvatarStack :presence={s} />
        </:col>
        <:col :field={:customer} />
        <:col :field={:ship_date} />
        <:col :field={:carrier} />
        <:col :field={:status} />
        <:expansion :let={s}>
          <ul data-part="shipment-lines" :read="lines <- {s}.lines">
            <li :for={l <- lines} data-line={l.id}>{l.description}: {text(l.kegs)} kegs</li>
          </ul>
        </:expansion>
      </DataTable>
    </div>
    """
  end
end
