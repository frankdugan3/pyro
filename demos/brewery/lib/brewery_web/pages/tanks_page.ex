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
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <Button :pm-run={create(Tank)} :pm-open-in="modal" variant={:solid} :shortcut="new_tank: N">New tank</Button>
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-search-counts>
        <:search name="ready" label="Ready" :pm-where="status == :available" />
      </FilterBar>
      <DataTable label="Tanks" :pm-bind="table" :pm-read="tanks <- Tank.read where {f} sort {table.sort}, name page 25"
        :pm-realtime="create prepend, update replace, destroy remove">
        <:col :pm-column={:name} :let={t} :pm-visibility="always">
          <Link :pm-to="TankPage(id: {t.id})" :pm-open-in="modal">{t.name}</Link>
          <AvatarStack :pm-presence={t} />
        </:col>
        <:col :pm-column={:kind} />
        <:col :pm-column={:capacity_l} label="Capacity" />
        <:col :pm-column={:status} :let={t}><Badge variant={t.status_tone}>{pm_text(t.status)}</Badge></:col>
        <:col :pm-column={:last_cleaned_on} label="Cleaned" />
        <:col :pm-column={:temperature_c} label="Temperature (°C)" :pm-visibility="optional" />
        <:col :pm-column={:location} :pm-visibility="optional" />
        <:row_actions :let={t}>
          <Menu label={"Actions for " <> t.name} icon_only size={:sm}>
            <MenuItem value="clean" icon="droplet" :pm-run={start_cleaning(t)}
              :pm-confirm="Take the tank out of service to clean it?">Start cleaning</MenuItem>
            <MenuItem value="available" icon="check-circle" :pm-run={mark_available(t)}>Mark available</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
