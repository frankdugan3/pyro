defmodule PyroManiac.Solid.NavigationEditorTest do
  use ExUnit.Case, async: true

  import Plug.Test

  alias PyroManiac.Solid.NavigationEditor

  # The editor of the source (`PyroManiac.Navigation.Editor` needs Igniter,
  # which this package does not have): it sends the move to the test.
  defmodule FakeEditor do
    @moduledoc false
    def rewrite(navigation, from, to, position) do
      send(self(), {:rewrite, navigation, from, to, position})

      if position == :into and to == [:home],
        do: {:error, [":home is not a group"]},
        else: {:ok, ["lib/navigation.ex"]}
    end
  end

  @opts NavigationEditor.init(otp_app: :pyro_maniac_solid, editor: FakeEditor)

  defp post(body, opts \\ @opts) do
    :post
    |> conn("/move", Jason.encode!(body))
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> NavigationEditor.call(opts)
  end

  defp body(conn), do: Jason.decode!(conn.resp_body)

  test "GET / reads the nodes of each navigation module" do
    conn = :get |> conn("/") |> NavigationEditor.call(@opts)
    assert conn.status == 200

    navigation =
      Enum.find(body(conn)["navigations"], &(&1["name"] == "PyroManiac.Solid.Test.Navigation"))

    assert [
             %{"kind" => "item", "name" => "home", "children" => []},
             %{"kind" => "group", "name" => "production", "label" => "Production"} = production,
             %{"kind" => "item", "name" => "docs", "label" => "Docs"}
           ] = navigation["nodes"]

    assert Enum.map(production["children"], & &1["name"]) == ["batches", "recipes"]
  end

  test "POST /move rewrites the source with the move" do
    conn =
      post(%{
        navigation: "PyroManiac.Solid.Test.Navigation",
        from: ["production", "recipes"],
        to: ["production", "batches"],
        position: "before"
      })

    assert conn.status == 200
    assert body(conn) == %{"ok" => true, "paths" => ["lib/navigation.ex"]}

    assert_received {:rewrite, PyroManiac.Solid.Test.Navigation, [:production, :recipes],
                     [:production, :batches], :before}
  end

  test "POST /move answers the error of the editor" do
    conn =
      post(%{
        navigation: "PyroManiac.Solid.Test.Navigation",
        from: ["docs"],
        to: ["home"],
        position: "into"
      })

    assert conn.status == 422
    assert body(conn)["error"] =~ ":home is not a group"
  end

  test "POST /move refuses an unknown navigation, position, or name, without making an atom" do
    move = %{navigation: "PyroManiac.Solid.Test.Navigation", from: ["docs"], to: ["home"]}

    assert post(Map.merge(move, %{navigation: "Nope", position: "after"})).status == 404
    assert post(Map.put(move, :position, "around")).status == 400
    assert post(Map.merge(move, %{to: [], position: "after"})).status == 400

    conn = post(Map.merge(move, %{to: ["no_such_name_in_any_navigation_x9"], position: "after"}))
    assert conn.status == 422
    assert body(conn)["error"] =~ "is not in the navigation"
    refute_received {:rewrite, _, _, _, _}
  end

  test "POST /move answers 501 without the editor (no Igniter)" do
    opts = NavigationEditor.init(otp_app: :pyro_maniac_solid, editor: NoSuchEditor)

    conn =
      post(
        %{
          navigation: "PyroManiac.Solid.Test.Navigation",
          from: ["docs"],
          to: ["home"],
          position: "after"
        },
        opts
      )

    assert conn.status == 501
    assert body(conn)["error"] =~ "needs Igniter"
  end
end
