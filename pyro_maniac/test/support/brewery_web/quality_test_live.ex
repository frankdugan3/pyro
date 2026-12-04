defmodule BreweryWeb.QualityTestLive do
  @moduledoc false

  def route, do: "/quality-tests"
  def authorize_with, do: {Brewery.QualityTest, :read}
end
