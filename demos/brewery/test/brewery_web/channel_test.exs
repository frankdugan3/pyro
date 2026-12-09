defmodule BreweryWeb.ChannelTest do
  @moduledoc """
  The channel of a page (PyroManiac.Solid.Channel): the realtime changes of
  the resources that it joins (the ids only; the client reads the records
  again through RPC) and the presence.
  """
  use ExUnit.Case, async: false

  import Phoenix.ChannelTest

  alias Brewery.Factory

  @endpoint BreweryWeb.Endpoint

  setup tags do
    Brewery.DataCase.setup_sandbox(tags)
    admin = Factory.user(:admin)
    %{admin: admin}
  end

  @batch "Brewery.Production.Batch"

  defp join_page(user, page, resources \\ [@batch]) do
    {:ok, reply, socket} =
      BreweryWeb.PyroManiacSocket
      |> socket("user:#{user.id}", %{actor: user})
      |> subscribe_and_join(PyroManiac.Solid.Channel, "pyro_maniac:page:#{page}", %{
        "resources" => resources,
        "presence" => true
      })

    assert reply == %{"resources" => [@batch]}
    socket
  end

  test "an update of a batch is a change of its resource", %{admin: admin} do
    batch = Factory.batch(admin, %{stage: :fermenting})
    _socket = join_page(admin, "batches")

    Ash.update!(batch, %{notes: "Dry hopped."}, actor: admin)

    assert_push "change", %{"resource" => @batch, "type" => "update", "id" => id}
    assert id == batch.id
  end

  test "only the resources of the app that the actor can read", %{admin: admin} do
    _socket = join_page(admin, "batches", [@batch, "Elixir.File", "BreweryWeb.Navigation"])
  end

  # A board places the card from the change: no read of its lanes.
  test "a move of a card: the change of the board has its lane and its rank", %{admin: admin} do
    batch = Factory.batch(admin, %{stage: :fermenting})
    _socket = join_page(admin, "batches")

    moved =
      Ash.update!(batch, %{stage: :conditioning, placement: :last},
        action: :move_card,
        actor: admin
      )

    assert_push "change", %{"resource" => @batch, "type" => "update"} = change

    assert change["id"] == batch.id
    assert change["actionName"] == "move_card"
    assert change["lane"] == "conditioning"
    assert change["previousLane"] == "fermenting"
    assert change["rank"] == moved.kanban_priority
  end

  test "the viewers of a page, and the editors of a record", %{admin: admin} do
    batch = Factory.batch(admin)
    socket = join_page(admin, "batches")

    assert_push "presence", %{
      "topic" => "pyro_maniac:presence:page:batches",
      "users" => _
    }

    ref =
      push(socket, "edit:start", %{
        "resource" => "Brewery.Production.Batch",
        "action" => "update",
        "ids" => [batch.id]
      })

    assert_reply ref, :ok

    assert_push "presence",
                %{
                  "topic" => "pyro_maniac:presence:edit:Brewery.Production.Batch:update",
                  "users" => [user]
                },
                1000

    assert user["ids"] == [batch.id]
    assert user["name"] == to_string(admin.name)
  end

  # A Card's edit (`lock`): the server stamps when it started and ignores the
  # browser's clock; another start of the same edit keeps the stamp.
  test "the server stamps when a Card's edit started", %{admin: admin} do
    batch = Factory.batch(admin)
    socket = join_page(admin, "batches")
    topic = "pyro_maniac:presence:edit:Brewery.Production.Batch:update"

    start = %{
      "resource" => @batch,
      "action" => "update",
      "ids" => [batch.id],
      "lock" => true,
      "since" => 1
    }

    before = System.system_time(:millisecond)

    ref = push(socket, "edit:start", start)
    assert_reply ref, :ok, %{"since" => since}
    assert since >= before
    assert_push "presence", %{"topic" => ^topic, "users" => [%{"since" => ^since}]}, 1000

    ref = push(socket, "edit:start", start)
    assert_reply ref, :ok, %{"since" => ^since}

    ref = push(socket, "edit:stop", %{"resource" => @batch, "action" => "update"})
    assert_reply ref, :ok
    ref = push(socket, "edit:start", Map.delete(start, "lock"))
    assert_reply ref, :ok, %{"since" => nil}
  end

  test "the move of a card: the presence has its drop target", %{admin: admin} do
    [batch, target] = [Factory.batch(admin), Factory.batch(admin)]
    socket = join_page(admin, "batches")
    topic = "pyro_maniac:presence:edit:Brewery.Production.Batch:move_card"

    ref =
      push(socket, "edit:start", %{
        "resource" => "Brewery.Production.Batch",
        "action" => "move_card",
        "ids" => [batch.id],
        "drop" => %{
          "lane" => "conditioning",
          "target" => target.id,
          "position" => "before",
          "x" => 1
        }
      })

    assert_reply ref, :ok
    assert_push "presence", %{"topic" => ^topic, "users" => [user]}, 1000
    assert user["ids"] == [batch.id]

    assert user["drop"] == %{
             "lane" => "conditioning",
             "target" => target.id,
             "position" => "before",
             "row" => nil
           }
  end

  # `:pm-presence`: the users on a record, for every page of the resource.
  test "the users on the records of a resource", %{admin: admin} do
    batch = Factory.batch(admin)
    brewer = Factory.user(:brewer)
    _list = join_page(admin, "BreweryWeb.BatchesPage")
    record = join_page(brewer, "BreweryWeb.BatchPage")
    topic = "pyro_maniac:presence:record:Brewery.Production.Batch"

    ref = push(record, "view:start", %{"resource" => @batch, "ids" => [batch.id]})
    assert_reply ref, :ok

    assert_push "presence", %{"topic" => ^topic, "users" => [%{"ids" => [_]} = user]}, 1000
    assert user["ids"] == [batch.id]
    assert user["id"] == brewer.id
    assert user["name"] == to_string(brewer.name)

    ref = push(record, "view:stop", %{"resource" => @batch})
    assert_reply ref, :ok
    assert BreweryWeb.Presence.list(topic) == %{}

    ref = push(record, "view:start", %{"resource" => "Elixir.File", "ids" => ["x"]})
    assert_reply ref, :error, %{reason: _}
  end

  # `:pm-presence={:page}`: the users on a page, shown to whoever may open it.
  test "the users on a page", %{admin: admin} do
    brewer = Factory.user(:brewer)
    topic = "pyro_maniac:presence:page:BreweryWeb.CellarPage"

    join = fn user ->
      BreweryWeb.PyroManiacSocket
      |> socket("user:#{user.id}", %{actor: user})
      |> subscribe_and_join(PyroManiac.Solid.Channel, "pyro_maniac:page:BreweryWeb.CellarPage", %{
        "resources" => [],
        "presence" => true
      })
    end

    {:ok, _, _} = join.(brewer)
    {:ok, _, _} = join.(admin)

    assert_push "presence", %{"topic" => ^topic, "users" => users}, 1000
    assert brewer.id in Enum.map(users, & &1["id"])
  end

  # The lanes of the cellar: the move of a lane has its edit topic.
  test "the move of a lane of the cellar", %{admin: admin} do
    stage = "Brewery.Production.CellarStage"

    {:ok, _, socket} =
      BreweryWeb.PyroManiacSocket
      |> socket("user:#{admin.id}", %{actor: admin})
      |> subscribe_and_join(PyroManiac.Solid.Channel, "pyro_maniac:page:BreweryWeb.CellarPage", %{
        "resources" => [stage],
        "presence" => true
      })

    ref = push(socket, "edit:start", %{"resource" => stage, "action" => "move", "ids" => ["s1"]})
    assert_reply ref, :ok

    assert_push "presence",
                %{
                  "topic" => "pyro_maniac:presence:edit:Brewery.Production.CellarStage:move",
                  "users" => [user]
                },
                1000

    assert user["ids"] == ["s1"]
  end

  test "an unknown resource or action of the page is refused", %{admin: admin} do
    socket = join_page(admin, "batches")
    ref = push(socket, "edit:start", %{"resource" => "Elixir.File", "action" => "rm"})
    assert_reply ref, :error, %{reason: _}
  end

  test "another topic is refused", %{admin: admin} do
    assert {:error, %{reason: _}} =
             BreweryWeb.PyroManiacSocket
             |> socket("user:#{admin.id}", %{actor: admin})
             |> subscribe_and_join(PyroManiac.Solid.Channel, "pyro_maniac:other:x")
  end
end
