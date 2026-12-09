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
        <:meta><AvatarStack :pm-presence={:page} /></:meta>
        <:actions>
          <Button :pm-run={create(Staff)} :pm-open-in="modal" variant={:solid} :shortcut="new_member: N">New member</Button>
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-search-counts>
        <:search name="by_name" label="Name" placeholder="Ana" :pm-where="contains(name, {input})" />
        <:search name="brewers" label="Brewers" :pm-where="role == :brewer" />
        <:search name="active" label="Active" :pm-where="active == true" />
      </FilterBar>
      <DataTable label="Staff" :pm-bind="table"
        :pm-read="team <- Staff.team where {f} sort {table.sort}, name page 25"
        :pm-realtime="create prepend, update replace">
        <:col :pm-column={:name} :let={person} label="Name" :pm-visibility="always">
          <Link :pm-to="StaffMemberPage(id: {person.id})" :pm-open-in="modal">{person.name}</Link>
          <AvatarStack :pm-presence={person} />
        </:col>
        <:col :pm-column={:role} label="Job" />
        <:col :pm-column={:email} />
        <:col :pm-column={:phone} />
        <:col :pm-column={:hired_on} label="Hired" />
        <:col :pm-column={:batch_count} label="Batches" />
        <:col :pm-column={:active} :let={person} :pm-visibility="optional">
          <Badge variant={if person.active, do: :success, else: :neutral}>{if person.active, do: "Active", else: "Left"}</Badge>
        </:col>
        <:row_actions :let={person}>
          <Menu label={"Actions for " <> person.name} icon_only size={:sm}>
            <MenuItem value="edit" icon="edit" :pm-run={update(person)} :pm-open-in="modal">Edit</MenuItem>
            <MenuSeparator />
            <MenuItem value="deactivate" icon="log-out" danger :pm-run={deactivate(person)}
              :pm-confirm="Deactivate this member? They brew no new batches.">Deactivate</MenuItem>
          </Menu>
        </:row_actions>
      </DataTable>
    </div>
    """
  end
end
