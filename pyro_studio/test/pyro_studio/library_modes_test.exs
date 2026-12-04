defmodule Pyro.Studio.LibraryModesTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Library
  alias Pyro.Studio.Web.PreviewController

  @stories %{
    "prefix" => "pyro",
    "modes" => [
      %{
        "name" => "density",
        "attribute" => "data-pyro-density",
        "values" => ["comfortable", "compact"],
        "default" => "comfortable"
      },
      %{
        "name" => "contrast",
        "attribute" => "data-pyro-contrast",
        "values" => ["system", "standard", "more"],
        "default" => "system"
      }
    ]
  }

  test "valid_modes keeps known modes with a value other than the default" do
    assert Library.valid_modes(@stories, %{
             "density" => "compact",
             "contrast" => "system",
             "theme" => "dark",
             "v" => "3"
           }) == %{"density" => "compact"}

    assert Library.valid_modes(@stories, density: "loose", contrast: "more") == %{
             "contrast" => "more"
           }

    assert Library.valid_modes(@stories, nil) == %{}
    assert Library.valid_modes(%{"modes" => nil}, %{"density" => "compact"}) == %{}
  end

  test "the preview shell forces the chosen modes on <html>" do
    component = %{"name" => "button", "tag" => "pyro-button"}
    story = %{"name" => "default"}
    cell = %{"id" => "default", "state" => "rest"}

    %{attrs: attrs} =
      PreviewController.shell(@stories, component, story, cell, "light", "live_view", %{
        "density" => "compact",
        "target" => "solid"
      })

    assert {"data-pyro-density", "compact"} in attrs
    assert {"data-pyro-modes", ~s({"density":"compact"})} in attrs
    refute Enum.any?(attrs, fn {k, _} -> k == "data-pyro-contrast" end)

    %{attrs: attrs} =
      PreviewController.shell(@stories, component, story, cell, "light", "live_view")

    refute Enum.any?(attrs, fn {k, _} -> k in ["data-pyro-density", "data-pyro-modes"] end)
  end
end
