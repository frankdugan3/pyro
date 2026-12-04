defmodule Pyro.Studio.CaptureTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Capture
  alias Pyro.Studio.Fixtures

  setup do
    {:ok, server} = Capture.start_link(name: nil)
    {:ok, server: server}
  end

  # A process that registers as an agent and forwards requests to the test.
  defp agent(server, status) do
    test = self()

    pid =
      spawn(fn ->
        :ok = Capture.register_agent(self(), server)
        :ok = Capture.update_agent(self(), status, %{"method" => "element"}, server)
        send(test, {:registered, self()})

        receive_loop(test)
      end)

    assert_receive {:registered, ^pid}
    pid
  end

  defp receive_loop(test) do
    receive do
      {:pyro_capture_request, request} ->
        send(test, {:request, self(), request})
        receive_loop(test)
    end
  end

  defp async_request(server, kind, params \\ %{}, timeout \\ 1_000) do
    Task.async(fn -> Capture.request(kind, params, server: server, timeout: timeout) end)
  end

  test "without agents a request fails at once", %{server: server} do
    assert Capture.request(:screenshot, %{}, server: server) == {:error, :no_capture_agent}
    assert Capture.request(:snapshot, %{}, server: server) == {:error, :no_capture_agent}
  end

  test "screenshots need capture on, snapshots do not", %{server: server} do
    pid = agent(server, "off")
    assert Capture.request(:screenshot, %{}, server: server) == {:error, :capture_not_enabled}

    task = async_request(server, :snapshot, %{cell: "default"})
    assert_receive {:request, ^pid, %{"kind" => "snapshot", "cell" => "default"} = request}

    assert :ok =
             Capture.resolve(request["id"], request["token"], {:json, %{"tag" => "x"}}, server)

    assert Task.await(task) == {:ok, %{"tag" => "x"}}
  end

  test "an ended track gives its own error", %{server: server} do
    agent(server, "ended")
    assert Capture.request(:screenshot, %{}, server: server) == {:error, :capture_ended}
  end

  test "register, send and resolve a screenshot", %{server: server} do
    pid = agent(server, "on")
    task = async_request(server, :screenshot, %{component: "button", width: 320})

    assert_receive {:request, ^pid, request}
    assert %{"kind" => "screenshot", "component" => "button", "width" => 320} = request
    assert request["upload"] == "/capture/#{request["id"]}"
    assert byte_size(request["token"]) >= 32
    assert Capture.pending(server) == [request["id"]]
    assert Capture.check(request["id"], request["token"], server) == {:ok, :screenshot}

    png = Fixtures.png(30, 12)
    meta = %{"crop" => "region", "dpr" => 2}
    assert :ok = Capture.resolve(request["id"], request["token"], {:png, png, meta}, server)

    assert {:ok, %{png: ^png, width: 30, height: 12, meta: ^meta}} = Task.await(task)
    assert Capture.pending(server) == []
  end

  test "tokens and ids are checked, and a request resolves once", %{server: server} do
    agent(server, "on")
    task = async_request(server, :screenshot)
    assert_receive {:request, _, %{"id" => id, "token" => token}}

    assert Capture.check(id, "wrong", server) == {:error, :forbidden}
    assert Capture.check(id, nil, server) == {:error, :forbidden}
    assert Capture.check("nope", token, server) == {:error, :not_found}
    assert Capture.resolve(id, "wrong", {:error, "x"}, server) == {:error, :forbidden}

    assert :ok = Capture.resolve(id, token, {:png, Fixtures.png(2, 2), %{}}, server)
    assert {:ok, _} = Task.await(task)

    assert Capture.resolve(id, token, {:png, Fixtures.png(2, 2), %{}}, server) ==
             {:error, :not_pending}

    assert Capture.check(id, "wrong", server) == {:error, :forbidden}
  end

  test "a browser error resolves the request with that error", %{server: server} do
    agent(server, "on")
    task = async_request(server, :screenshot)
    assert_receive {:request, _, %{"id" => id, "token" => token}}
    assert :ok = Capture.resolve(id, token, {:error, "part not found"}, server)
    assert Task.await(task) == {:error, {:capture_failed, "part not found"}}
  end

  test "requests time out and late uploads are refused", %{server: server} do
    agent(server, "on")
    task = async_request(server, :screenshot, %{}, 50)
    assert_receive {:request, _, %{"id" => id, "token" => token}}
    assert Task.await(task) == {:error, {:capture_timeout, 50}}

    assert Capture.resolve(id, token, {:png, Fixtures.png(2, 2), %{}}, server) ==
             {:error, :not_pending}
  end

  test "pending requests fail when their agent goes away", %{server: server} do
    pid = agent(server, "on")
    task = async_request(server, :screenshot)
    assert_receive {:request, ^pid, _}
    Process.exit(pid, :kill)
    assert Task.await(task) == {:error, :agent_gone}
    assert Capture.agents(server) == []
  end

  test "the most recently updated agent with capture on gets the request", %{server: server} do
    first = agent(server, "on")
    second = agent(server, "on")
    _off = agent(server, "off")

    task = async_request(server, :screenshot, %{}, 100)
    assert_receive {:request, ^second, _}
    refute_received {:request, ^first, _}
    assert {:error, {:capture_timeout, 100}} = Task.await(task)

    assert [%{status: "off"}, %{pid: ^second, status: "on"}, %{pid: ^first}] =
             Capture.agents(server)
  end

  test "updating an unknown agent fails", %{server: server} do
    assert Capture.update_agent(self(), "on", %{}, server) == {:error, :not_registered}
  end

  test "stdio mode refuses captures" do
    Fixtures.put_env(:mcp_stdio, true)
    assert Capture.request(:screenshot, %{}) == {:error, :stdio_capture}
  end

  test "png helpers" do
    assert Capture.png_size(Fixtures.png(33, 7)) == {33, 7}
    assert Capture.png_size("nope") == {0, 0}
    assert Capture.png?(Fixtures.png(1, 1))
    refute Capture.png?("GIF89a")
  end
end
