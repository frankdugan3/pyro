defmodule PyroManiac.Fixtures.Library do
  @moduledoc false
  # The fixture components as a library, for the fixture app.
  use Pyro.Library,
    design: "./design.json",
    components: [
      PyroManiac.Fixtures.Table,
      PyroManiac.Fixtures.Link,
      PyroManiac.Fixtures.Box,
      PyroManiac.Fixtures.Button,
      PyroManiac.Fixtures.MenuItem,
      PyroManiac.Fixtures.Input,
      PyroManiac.Fixtures.Filter,
      PyroManiac.Fixtures.Grid,
      PyroManiac.Fixtures.Pager
    ]

  description "The fixture components of the Ash directives."
  guide "A test library."
  npm_scope "@fixtures"
end

defmodule PyroManiac.Fixtures.UI do
  @moduledoc false
  # The fixture app (`PyroManiac.App`): its pages link to each other.
  use PyroManiac.App,
    libraries: [PyroManiac.Fixtures.Library, PyroManiac.Fixtures.Display],
    design: "./design.json",
    frameworks: [:solid],
    solid_output: "tmp/fixture_app/solid"
end

defmodule PyroManiac.Fixtures.AppStage do
  @moduledoc false
  # An app component with a resource prop.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.Brew.Batch

  component :app_stage do
    prop :batch, Batch, required?: true

    template ~PYRO"""
    <span data-stage={batch.stage}>{batch.recipe.name}</span>
    """
  end
end

defmodule PyroManiac.Fixtures.AppBatches do
  @moduledoc false
  # A page with a read whose rows render an app component and link to
  # another page, which links back.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.{AppBatch, AppStage}
  alias PyroManiac.Fixtures.Brew.Batch

  component :app_batches do
    route "/batches"
    title "Batches"
    authorize_with(Batch)

    template ~PYRO"""
    <div>
      <Table :read="batches <- Batch.read sort -batch_number page 25">
        <:row :let={b}>
          <Link :to="AppBatch(id: {b.id})" :open="modal">{b.batch_number}</Link>
          <AppStage batch={b} />
        </:row>
      </Table>
      <p>{batches.count}</p>
    </div>
    """
  end
end

defmodule PyroManiac.Fixtures.AppBatchFields do
  @moduledoc false
  # A form fragment: the inputs of the batch's create and update.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.Brew.Batch

  component :app_batch_fields do
    form_fragment(Batch, actions: [:create, :update])

    template ~PYRO"""
    <div>
      <Input :field={:batch_number} />
      <Input :if={form.stage != :planned} :field={:notes} label="Brew log" />
    </div>
    """
  end
end

defmodule PyroManiac.Fixtures.AppBatchActions do
  @moduledoc false
  # The actions of a batch: runs, a confirmation, a form of a fragment, a
  # page's form, and a link on a button.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.{AppBatchFields, AppBatches}
  alias PyroManiac.Fixtures.Brew.Batch

  component :app_batch_actions do
    route "/batches/:id/edit"

    template ~PYRO"""
    <div :get="batch <- Batch.read where id == {param(:id)}">
      <Button :run={advance(batch)} :confirm="Move it on?">Next</Button>
      <Button :run={create(Batch)} :open="modal" :draft={:recover} :form-fragment={AppBatchFields}>New</Button>
      <Button :run={dump(batch)} :confirm={if batch.stage == :planned, do: "Dump a planned batch?"}>Dump</Button>
      <Button :can={destroy(batch)} :to="AppBatches">Back</Button>
      <form :form="update(batch)" :draft={:guard}>
        <AppBatchFields />
        <Input :field={:brew_date} />
      </form>
      <div role="menu">
        <MenuItem value="advance" :run={advance(batch)} :confirm="Move it on?">Next</MenuItem>
        <MenuItem value="back" :to="AppBatches">Back</MenuItem>
      </div>
    </div>
    """
  end
end

defmodule PyroManiac.Fixtures.AppRecipePlan do
  @moduledoc false
  # Nested forms: the rows of a managed argument, a form per batch in a
  # `:for`, and a clone.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.AppBatchFields
  alias PyroManiac.Fixtures.Brew.Recipe

  component :app_recipe_plan do
    route "/recipes/:id/plan"

    template ~PYRO"""
    <div :get="recipe <- Recipe.read where id == {param(:id)}">
      <form :form="f <- plan(recipe)">
        <Input :field={:name} />
        <div :inputs={b <- :batches}>
          <Input :field={b[:batch_number]} />
          <Input :if={f.name != "Pale"} :field={b[:notes]} />
          <Button :run={remove(b)}>Remove</Button>
        </div>
        <Button :run={add(:batches)}>Add</Button>
      </form>
      <div :read="batches <- {recipe}.batches">
        <form :for={b <- batches} :form="update(b)">
          <Input :field={:notes} />
          <Button :run={clone(b)} :open="modal" :form-fragment={AppBatchFields}>Clone</Button>
        </form>
      </div>
    </div>
    """
  end
end

defmodule PyroManiac.Fixtures.AppTests do
  @moduledoc false
  # `:field` columns without a body: a date-time and an attachment's files
  # show with the library's Time and AttachmentBadge.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.Brew.QualityTest

  component :app_tests do
    template ~PYRO"""
    <div>
      <Grid :read="tests <- QualityTest.read">
        <:col :field={:kind} />
        <:col :field={:tested_at} />
        <:col :field={:reports} />
      </Grid>
    </div>
    """
  end
end
