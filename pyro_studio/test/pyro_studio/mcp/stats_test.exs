defmodule Pyro.Studio.MCP.StatsTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.MCP.Stats

  test "await_ready waits for the URL to take connections" do
    # The test endpoint serves /mcp on studio_url.
    assert :ok = Stats.await_ready(Application.fetch_env!(:pyro_studio, :studio_url), 2_000)

    # A port that nothing listens on times out.
    {:ok, socket} = :gen_tcp.listen(0, [])
    {:ok, port} = :inet.port(socket)
    :gen_tcp.close(socket)

    assert {:error, message} = Stats.await_ready("http://127.0.0.1:#{port}/mcp", 300)
    assert message =~ "not reachable"
  end

  test "a failed call counts as failed" do
    before = Stats.get()
    Stats.called("snapshot", false, 12)

    stats =
      Enum.find_value(1..100, fn _ ->
        stats = Stats.get()
        if stats.calls > before.calls, do: stats, else: Process.sleep(10) && nil
      end)

    assert stats.failed == before.failed + 1
    assert %{tool: "snapshot", ok?: false, ms: 12} = stats.last
  end
end
