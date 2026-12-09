defmodule BreweryWeb.BatchComments do
  @moduledoc """
  The comments of a batch, in a drawer next to the batch: the thread
  (`Brewery.Production.Comment`), oldest first, and a composer that
  mentions people (a mention notifies them). The thread follows the new
  comments of others.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.Batch

  # A route of its own, so a layer of it survives a reload; it opens as a
  # drawer from its links.
  component :batch_comments do
    route "/batches/:id/comments"
    title("Comments")
    description "The comments on a batch."
    authorize_with(Batch)

    template ~PYRO"""
    <div :pm-get="batch <- Batch.read where id == {param(:id)}">
      <PageHeader title={"Comments on " <> batch.batch_number} />
      <Comments label={"Comments on " <> batch.batch_number} :pm-comments={{batch, Brewery.Production.Comment}} />
    </div>
    """
  end
end
