defmodule PyroManiac.Fixtures.AppBatch do
  @moduledoc false
  # A page with a param: a get, and a read of its relationship.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.AppBatches
  alias PyroManiac.Fixtures.Brew.Batch

  component :app_batch do
    route "/batches/:id"

    template ~PYRO"""
    <div :get="batch <- Batch.read where id == {param(:id)}">
      <h1>{batch.batch_number}</h1>
      <Box :read="tests <- {batch}.quality_tests">
        <p :for={t <- tests}>{t.kind}</p>
      </Box>
      <Link :to="AppBatches">All batches</Link>
    </div>
    """
  end
end

defmodule PyroManiac.Fixtures.AppBatchList do
  @moduledoc false
  # A page with a FilterBar `:as="f"` and a Table `:as`-less read that takes
  # it: the target of a link's `with`.
  use PyroManiac.Fixtures.UI, :component
  alias PyroManiac.Fixtures.Brew.Batch

  component :app_batch_list do
    route "/batch-list"

    template ~PYRO"""
    <div>
      <Filter :as="f" />
      <Table :read="batches <- Batch.read where {f} page 25">
        <:row :let={b}>{b.batch_number}</:row>
      </Table>
    </div>
    """
  end
end
