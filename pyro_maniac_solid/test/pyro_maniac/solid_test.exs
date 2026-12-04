defmodule PyroManiac.SolidTest do
  use ExUnit.Case, async: true

  doctest PyroManiac.Solid.Json

  test "navigations/1 lists the navigation modules" do
    assert PyroManiac.Solid.navigations(:pyro_maniac_solid) == [
             PyroManiac.Solid.Test.GuardedNavigation,
             PyroManiac.Solid.Test.Navigation
           ]
  end

  test "find_navigation/2 finds a navigation by its name, and nothing else" do
    assert PyroManiac.Solid.find_navigation(
             :pyro_maniac_solid,
             "PyroManiac.Solid.Test.Navigation"
           ) ==
             PyroManiac.Solid.Test.Navigation

    assert PyroManiac.Solid.find_navigation(:pyro_maniac_solid, "PyroManiac.Solid.Test.Other") ==
             nil

    assert PyroManiac.Solid.find_navigation(:pyro_maniac_solid, nil) == nil
  end

  test "find_resource/2 finds a resource with PyroManiac.Resource by its name, and nothing else" do
    assert PyroManiac.Solid.find_resource(:pyro_maniac_solid, "PyroManiac.Solid.Test.Batch") ==
             PyroManiac.Solid.Test.Batch

    assert PyroManiac.Solid.find_resource(:pyro_maniac_solid, "PyroManiac.Solid.Test.BatchesPage") ==
             nil

    assert PyroManiac.Solid.find_resource(:pyro_maniac_solid, "Elixir.File") == nil
    assert PyroManiac.Solid.find_resource(:pyro_maniac_solid, nil) == nil
  end

  test "msgids/0 has the messages of the runtime and of the companion" do
    msgids = PyroManiac.Solid.msgids()
    assert "Save" in msgids
    assert "The preview failed." in msgids
  end

  test "the app's msgids have the messages of the runtime, without adding them by hand" do
    msgids = PyroManiac.Gettext.msgids(:pyro_maniac_solid)
    assert "Load more" in msgids
    assert "%{user} changed %{changes}" in msgids
    assert "The preview failed." in msgids
  end
end
