defmodule BreweryWeb.TankPage do
  @moduledoc """
  A tank (from `mix pyro_maniac.gen.page`): its fields, its actions, and
  the batches that it holds, each linking to its batch. Edit opens the
  update form; Start cleaning shows only to a user who may run it (`:can`
  on the cleaning note). Its temperature is the probe's last reading,
  read when the page loads: a reading sends no notification (`except` of
  the tank's `realtime`), while a change of the tank shows at once. From
  the tanks it opens as a modal.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Tank
  alias BreweryWeb.{BatchPage, TanksPage}

  component :tank_page do
    route "/tanks/:id"
    title("Tank")
    description "A vessel of the brewery, its state and its batches."
    authorize_with(Tank)

    template ~PYRO"""
    <div :get="tank <- Tank.read where id == {param(:id)}" :realtime="update replace, destroy remove">
      <PageHeader title={tank.name}>
        <:meta>
          <Badge variant={tank.status_tone}>{text(tank.status)}</Badge>
          <AvatarStack :presence={tank} />
        </:meta>
        <:actions>
          <Button :run={update(tank)} :open="modal" variant={:solid}>Edit</Button>
          <Button :run={start_cleaning(tank)} :confirm="Take the tank out of service to clean it?">Start cleaning</Button>
          <Button :run={mark_available(tank)}>Mark available</Button>
          <Button :to="TanksPage">All tanks</Button>
        </:actions>
      </PageHeader>
      <Value label="Kind">{text(tank.kind)}</Value>
      <Value label="Capacity">{text(tank.capacity_l)}</Value>
      <Value label="Location">{tank.location}</Value>
      <Value label="Last cleaned">{text(tank.last_cleaned_on)}</Value>
      <Value label="Temperature">
        <span :if={tank.temperature_c != nil} data-part="temperature">{text(tank.temperature_c)} °C</span>
      </Value>
      <p :can={start_cleaning(tank)} data-part="cleaning-note">
        Clean the tank after each batch: Start cleaning takes it out of service.
      </p>
      <Section title="Batches" :read="held <- {tank}.batches sort -brew_date limit 10">
        <ul>
          <li :for={b <- held}>
            <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
            {text(b.stage)}
          </li>
        </ul>
      </Section>
    </div>
    """
  end
end
