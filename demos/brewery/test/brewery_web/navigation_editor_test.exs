defmodule BreweryWeb.NavigationEditorTest do
  @moduledoc """
  The navigation editor of the dev routes (`/dev/navigation_editor`, not
  compiled in the test router): `PyroManiac.Solid.NavigationEditor` with the
  real editor of the source (Igniter is a dependency of dev and test). A
  refused move writes nothing; the moves that write are tested in
  pyro_maniac (`PyroManiac.Navigation.EditorTest`, in a temporary project).
  """
  use ExUnit.Case, async: true

  import Plug.Test

  alias PyroManiac.Solid.NavigationEditor

  @opts NavigationEditor.init(otp_app: :brewery)
  @source "lib/brewery_web/navigation.ex"

  test "reads the tree of the brewery's navigation" do
    conn = :get |> conn("/") |> NavigationEditor.call(@opts)
    assert conn.status == 200

    [navigation] = Jason.decode!(conn.resp_body)["navigations"]
    assert navigation["name"] == "BreweryWeb.Navigation"

    assert Enum.map(navigation["nodes"], & &1["name"]) ==
             ~w(dashboard today reports batches recipes shipments ingredients ingredient_categories cellar quality_tests docs)
  end

  test "a refused move answers the error of the source, and writes nothing" do
    before = File.read!(@source)

    conn =
      :post
      |> conn(
        "/move",
        Jason.encode!(%{
          navigation: "BreweryWeb.Navigation",
          from: ["docs"],
          to: ["dashboard"],
          position: "into"
        })
      )
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> NavigationEditor.call(@opts)

    assert conn.status == 422
    assert Jason.decode!(conn.resp_body)["error"] =~ ":dashboard is not a group"
    assert File.read!(@source) == before
  end
end
