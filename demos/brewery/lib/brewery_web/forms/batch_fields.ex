defmodule BreweryWeb.BatchFields do
  @moduledoc """
  The inputs of a batch's create and update: the form of New batch on the
  batches, and the form of a batch's page. The measures are inputs of the
  update only, so they show only in its form (`action_of(form) == :update`).
  The brewer is one of the active staff (`:read` on its Combobox).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, Staff}

  component :batch_fields do
    form_fragment(Batch, actions: [:create, :update], as: :form)

    template ~PYRO"""
    <div>
      <FormGrid label="The batch">
        <TextInput :field={:batch_number} />
        <Select :field={:stage} />
        <Select :field={:recipe_id} />
        <Combobox :field={:brewer_id} :read="brewers <- Staff.read where active == true sort name" />
        <Combobox :field={:tank_id} />
      </FormGrid>
      <FormGrid label="Dates">
        <DateInput :field={:brew_date} />
        <DateInput :field={:package_date} />
        <TextInput :field={:volume} type="number" />
      </FormGrid>
      <Section :if={action_of(form) == :update and form.stage != :planned} title="Measures">
        <FormGrid label="Gravity">
          <TextInput :field={:actual_og} label="OG" />
          <TextInput :field={:actual_fg} label="FG" />
        </FormGrid>
      </Section>
      <Textarea :field={:notes} label="Brew log" />
    </div>
    """
  end
end
