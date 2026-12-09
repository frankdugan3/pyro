defmodule BreweryWeb.StaffMemberPage do
  @moduledoc """
  A member of the team, for the managers: the job, how to reach them,
  the day they started, and the batches that they brewed, each linking to
  its batch. Edit opens the update form; Deactivate (a member who leaves)
  asks first. From the staff it opens as a modal.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Staff
  alias BreweryWeb.{BatchPage, StaffPage, StageProgress}

  component :staff_member_page do
    route "/staff/:id"
    title("Staff member")
    description "A member of the team and the batches that they brewed."
    authorize_with(Staff, :team)

    template ~PYRO"""
    <div :get="member <- Staff.team where id == {param(:id)}" :realtime="update replace">
      <PageHeader title={member.name}>
        <:meta>
          <Badge>{text(member.role)}</Badge>
          <Badge :if={member.active == false} variant={:neutral}>Left</Badge>
          <AvatarStack :presence={member} />
        </:meta>
        <:actions>
          <Button :run={update(member)} :open="modal" variant={:solid} :shortcut="edit: E">Edit</Button>
          <Button :if={member.active} :run={deactivate(member)}
            :confirm="Deactivate this member? They brew no new batches.">Deactivate</Button>
          <Button :to="StaffPage">All staff</Button>
        </:actions>
      </PageHeader>
      <Value label="Email">{member.email}</Value>
      <Value label="Phone">{member.phone}</Value>
      <Value label="Hired">{text(member.hired_on)}</Value>
      <p :if={member.bio != nil} data-part="bio">{member.bio}</p>
      <Section title="Batches brewed">
        <DataTable label="Batches brewed" :read="brewed <- {member}.batches sort -brew_date limit 10">
          <:col :field={:batch_number} label="Batch" :let={b}>
            <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
          </:col>
          <:col :field={:recipe} />
          <:col :field={:stage} :let={b}><StageProgress batch={b} /></:col>
          <:col :field={:brew_date} label="Brew day" />
        </DataTable>
        <EmptyState :if={member.batch_count == 0} title="No batches yet" />
      </Section>
    </div>
    """
  end
end
