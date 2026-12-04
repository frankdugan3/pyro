defmodule BreweryWeb.RecipeLive do
  @moduledoc false

  def route, do: "/recipes"
  def authorize_with, do: {Brewery.Recipe, :read}
end
