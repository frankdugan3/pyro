defmodule BreweryWeb.BatchFields do
  @moduledoc """
  The inputs of a batch's create and update: the form of New batch on the
  batches, and the form of a batch's page. The measures are inputs of the
  update only, so they show only in its form (`pm_action_of(form) == :update`).
  The brewer is one of the active staff (`:pm-options` on its Combobox).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, Staff}

  component :batch_fields do
    form_fragment(Batch, actions: [:create, :update], as: :form)

    template ~PYRO"""
    <div>
      <FormGrid label="The batch">
        <TextInput :pm-field={:batch_number} />
        <Select :pm-field={:stage} />
        <Select :pm-field={:recipe_id} />
        <Combobox :pm-field={:brewer_id} :pm-options="brewers <- Staff.read where active == true sort name" />
        <Combobox :pm-field={:tank_id} />
      </FormGrid>
      <FormGrid label="Dates">
        <DateInput :pm-field={:brew_date} />
        <DateInput :pm-field={:package_date} />
        <TextInput :pm-field={:volume} type="number" />
      </FormGrid>
      <Section :if={pm_action_of(form) == :update and form.stage != :planned} title="Measures">
        <FormGrid label="Gravity">
          <TextInput :pm-field={:actual_og} label="OG" />
          <TextInput :pm-field={:actual_fg} label="FG" />
        </FormGrid>
      </Section>
      <Textarea :pm-field={:notes} label="Brew log" />
    </div>
    """
  end
end
