defmodule BreweryWeb.TanksPage do
  @moduledoc """
  The vessels of the brewhouse and the cellar (from `mix
  pyro_maniac.gen.page`): a filter bar (the tanks that are ready, by
  kind), a table of them by name, each linked to its page, which opens as
  a modal, with its status and its actions (Start cleaning, Mark
  available); New tank opens the create form.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Tank
  alias BreweryWeb.TankPage

  component :tanks_page do
    route "/tanks"
    title("Tanks")
    description "The vessels of the brewhouse and the cellar, and their state."
    authorize_with(Tank)

    template ~PYRO"""
    <div>
      <PageHeader title="Tanks">
        <:meta><AvatarStack :presence={:page} /></:meta>
        <:actions>
          <Button :run={create(Tank)} :open="modal" variant={:solid} :shortcut="new_tank: N">New tank</Button>
        </:actions>
      </PageHeader>
      <FilterBar :as="f" :facets>
        <:search name="ready" label="Ready" :where="status == :available" />
      </FilterBar>
      <DataTable label="Tanks" :as="table" :read="tanks <- Tank.read where {f} sort {table.sort}, name page 25"
        :realtime="create prepend, update replace, destroy remove">
        <:col :field={:name} :let={t} :show="always">
          <Link :to="TankPage(id: {t.id})" :open="modal">{t.name}</Link>
          <AvatarStack :presence={t} />
        </:col>
        <:col :field={:kind} />
        <:col :field={:capacity_l} label="Capacity" />
        <:col :field={:status} :let={t}><Badge variant={t.status_tone}>{text(t.status)}</Badge></:col>
        <:col :field={:last_cleaned_on} label="Cleaned" />
        <:col :field={:temperature_c} label="Temperature (°C)" :show="optional" />
        <:col :field={:location} :show="optional" />
        <:row_actions :let={t}>
          <Menu label={"Actions for " <> t.name} icon_only size={:sm}>
            <MenuItem value="clean" icon="droplet" :run={start_cleaning(t)}
              :confirm="Take the tank out of service to clean it?">Start cleaning</MenuItem>
            <MenuItem value="available" icon="check-circle" :run={mark_available(t)}>Mark available</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
