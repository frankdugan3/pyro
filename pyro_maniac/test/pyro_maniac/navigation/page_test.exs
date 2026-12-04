defmodule PyroManiac.Navigation.PageTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Navigation.Page

  test "a page is a module with route/0" do
    assert Page.page?(BreweryWeb.RecipeLive)
    refute Page.page?(BreweryWeb.HomeLive)
    refute Page.page?(NoSuchModule)

    assert Page.route(BreweryWeb.RecipeLive) == "/recipes"
    assert Page.route(BreweryWeb.HomeLive) == nil
  end

  test "authorize_with/1 is the read that the page names, or nil" do
    assert Page.authorize_with(BreweryWeb.RecipeLive) == {Brewery.Recipe, :read}
    assert Page.authorize_with(BreweryWeb.HomeLive) == nil
  end
end
