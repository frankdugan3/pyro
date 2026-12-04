defmodule Pyro.Studio.LibraryTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Library

  test "loads stories.json" do
    stories = Library.stories()
    assert stories["prefix"] == "pyro"
    assert stories["themes"] == ["light", "dark"]
    assert [%{"name" => "button"}, %{"name" => "badge"}] = stories["components"]
  end

  test "a missing stories.json reads as an empty catalog" do
    assert %{"components" => [], "prefix" => "pyro"} = Library.stories("/nonexistent")
  end

  test "an invalid stories.json reads as an empty catalog" do
    dir = Path.join(System.tmp_dir!(), "pyro-bad-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "stories.json"), "{not json")
    assert %{"components" => []} = Library.stories(dir)
    File.rm_rf!(dir)
  end

  test "finds components by name, tag or module" do
    stories = Library.stories()
    assert %{"name" => "button"} = Library.component(stories, "button")
    assert %{"name" => "button"} = Library.component(stories, "pyro-button")
    assert %{"name" => "button"} = Library.component(stories, "Pyro.Components.Button")
    assert Library.component(stories, "nope") == nil
  end

  test "lookup/4 defaults to the first story and cell" do
    stories = Library.stories()

    assert {:ok, _, %{"name" => "default"}, %{"id" => "default"}} =
             Library.lookup(stories, "button")

    assert {:ok, _, %{"name" => "matrix"}, %{"id" => "confirm-dark-rest", "theme" => "dark"}} =
             Library.lookup(stories, "button", "matrix", "confirm-dark-rest")

    assert {:error, {:not_found, :story}} = Library.lookup(stories, "button", "nope")
    assert {:error, {:not_found, :cell}} = Library.lookup(stories, "button", "matrix", "nope")
    assert {:error, {:not_found, :component}} = Library.lookup(stories, "nope")
  end

  test "reads stories.json and design/tokens.dtcg.json below the dist root" do
    root = Pyro.Studio.dist_path()
    assert File.regular?(Path.join(root, "stories.json"))
    assert Pyro.Studio.dist_path("css/tokens.css") == Path.join(root, "css/tokens.css")
    assert %{"light" => _, "dark" => _} = Library.tokens(root)
    assert Library.tokens("/nonexistent") == nil
  end
end
