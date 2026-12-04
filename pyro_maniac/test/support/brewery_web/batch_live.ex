defmodule BreweryWeb.BatchLive do
  @moduledoc false

  def route, do: "/batches"
  def authorize_with, do: {Brewery.Batch, :read}
end
