defmodule BreweryWeb.NewRecipeSteps do
  @moduledoc """
  The form of New recipe on the recipes, in steps: the beer, its targets,
  the tasting (optional), and a review. Next checks a step's inputs; the
  last step creates the recipe.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Recipe

  component :new_recipe_steps do
    form_fragment(Recipe, actions: [:create], as: :form)

    template ~PYRO"""
    <div>
    <Steps label="New recipe">
      <Step value="basics" label="The beer" description="The name and the style of the beer.">
        <TextInput :pm-field={:name} autofocus />
        <Select :pm-field={:style} />
        <Textarea :pm-field={:description} />
      </Step>
      <Step value="targets" label="The targets" description="What the brewer aims for.">
        <Row>
          <TextInput :pm-field={:target_og} type={:number} label="OG" />
          <TextInput :pm-field={:target_fg} type={:number} label="FG" />
        </Row>
        <Row>
          <TextInput :pm-field={:target_abv} type={:number} label="ABV" />
          <TextInput :pm-field={:ibu} type={:number} label="IBU" />
          <TextInput :pm-field={:srm} type={:number} label="SRM" />
        </Row>
        <TextInput :pm-field={:batch_size_l} type={:number} label="Batch size (L)" />
      </Step>
      <Step value="tasting" label="Tasting" optional>
        <Textarea :pm-field={:tasting_notes} label="Tasting notes" />
      </Step>
      <Step value="review" label="Review">
        <dl>
          <dt>Name</dt>
          <dd>{form.name}</dd>
          <dt>Gravity</dt>
          <dd>
            <span :if={form.target_og != nil}>{format(form.target_og, :number)}</span>
            →
            <span :if={form.target_fg != nil}>{format(form.target_fg, :number)}</span>
          </dd>
          <dt>ABV</dt>
          <dd><span :if={form.target_abv != nil}>{format(form.target_abv, :number)}</span></dd>
        </dl>
      </Step>
    </Steps>
    </div>
    """
  end
end
