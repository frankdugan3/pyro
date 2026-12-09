defmodule BreweryWeb.StaffPage do
  @moduledoc """
  The team of the brewery, for the managers (`authorize_with Staff,
  :team`: the menu shows it only to an admin or a manager): the people by
  name, found by their name or their job (with its counts), sorted by the
  headers, with the batches that each brewed. Each opens as a modal
  (`BreweryWeb.StaffMemberPage`); a row's Deactivate asks first; New
  member opens the create form.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Staff
  alias BreweryWeb.StaffMemberPage

  component :staff_page do
    route "/staff"
    title("Staff")
    description "The people of the brewery: their jobs, how to reach them, and their batches."
    authorize_with(Staff, :team)

    template ~PYRO"""
    <div>
      <PageHeader title="Staff">
        <:meta><AvatarStack :presence={:page} /></:meta>
        <:actions>
          <Button :run={create(Staff)} :open="modal" variant={:solid} :shortcut="new_member: N">New member</Button>
        </:actions>
      </PageHeader>
      <FilterBar :as="f" :facets>
        <:search name="by_name" label="Name" placeholder="Ana" :where="contains(name, {input})" />
        <:search name="brewers" label="Brewers" :where="role == :brewer" />
        <:search name="active" label="Active" :where="active == true" />
      </FilterBar>
      <DataTable label="Staff" :as="table"
        :read="team <- Staff.team where {f} sort {table.sort}, name page 25"
        :realtime="create prepend, update replace">
        <:col :field={:name} :let={person} label="Name" :show="always">
          <Link :to="StaffMemberPage(id: {person.id})" :open="modal">{person.name}</Link>
          <AvatarStack :presence={person} />
        </:col>
        <:col :field={:role} label="Job" />
        <:col :field={:email} />
        <:col :field={:phone} />
        <:col :field={:hired_on} label="Hired" />
        <:col :field={:batch_count} label="Batches" />
        <:col :field={:active} :let={person} :show="optional">
          <Badge variant={if person.active, do: :success, else: :neutral}>{if person.active, do: "Active", else: "Left"}</Badge>
        </:col>
        <:row_actions :let={person}>
          <Menu label={"Actions for " <> person.name} icon_only size={:sm}>
            <MenuItem value="edit" icon="edit" :run={update(person)} :open="modal">Edit</MenuItem>
            <MenuSeparator />
            <MenuItem value="deactivate" icon="log-out" danger :run={deactivate(person)}
              :confirm="Deactivate this member? They brew no new batches.">Deactivate</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
