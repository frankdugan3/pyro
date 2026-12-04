defmodule Pyro.Studio.MCP.Stats do
  @moduledoc """
  What Studio's MCP server has served: the clients that connected (their
  `clientInfo`) and the tool calls, with the last one and the failures.
  `Pyro.Studio.MCP.Server` records them; `get/0` reads them, and
  `Pyro.Studio.Agent` publishes them with its state.

  `await_ready/2` waits until the server takes connections at its URL, so
  the agent is not started before it can reach the server.
  """

  use GenServer

  @table __MODULE__
  @max_clients 10

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  `%{up?:, clients: [%{name:, version:, at:}], calls:, failed:, tools: %{name => count},
  last: %{tool:, ok?:, ms:, at:} | nil}`. `up?` is whether the server runs.
  """
  def get do
    base =
      case :ets.whereis(@table) do
        :undefined -> empty()
        _ -> :ets.lookup_element(@table, :stats, 2)
      end

    %{base | up?: up?()}
  end

  @doc "Records a client's `initialize`."
  def initialized(params) do
    info = (is_map(params) && (params["clientInfo"] || params[:clientInfo])) || %{}

    client = %{
      name: info["name"] || info[:name] || "unknown",
      version: info["version"] || info[:version],
      at: DateTime.utc_now()
    }

    change(fn s -> %{s | clients: Enum.take([client | s.clients], @max_clients)} end)
  end

  @doc "Records a tool call: its name, whether it succeeded and how long it took."
  def called(tool, ok?, ms) do
    change(fn s ->
      %{
        s
        | calls: s.calls + 1,
          failed: if(ok?, do: s.failed, else: s.failed + 1),
          tools: Map.update(s.tools, tool, 1, &(&1 + 1)),
          last: %{tool: tool, ok?: ok?, ms: ms, at: DateTime.utc_now()}
      }
    end)
  end

  @doc "Whether the MCP runtime runs."
  def up?, do: Process.whereis(Pyro.Studio.MCP.Runtime) != nil

  @doc """
  Waits until the MCP server runs and its URL takes TCP connections, up to
  `timeout` ms. Returns `:ok` or `{:error, reason}`.
  """
  def await_ready(url, timeout \\ 30_000) do
    %URI{host: host, port: port} = URI.parse(url)
    deadline = System.monotonic_time(:millisecond) + timeout
    wait(String.to_charlist(host || "127.0.0.1"), port || 80, deadline)
  end

  defp wait(host, port, deadline) do
    ready? =
      up?() and
        case :gen_tcp.connect(host, port, [:binary, active: false], 500) do
          {:ok, socket} ->
            :gen_tcp.close(socket)
            true

          {:error, _} ->
            false
        end

    cond do
      ready? ->
        :ok

      System.monotonic_time(:millisecond) >= deadline ->
        {:error, "Studio's MCP server is not reachable at #{host}:#{port}"}

      true ->
        Process.sleep(100)
        wait(host, port, deadline)
    end
  end

  # Server --------------------------------------------------------------------

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :protected, read_concurrency: true])
    :ets.insert(@table, {:stats, empty()})
    {:ok, nil}
  end

  @impl true
  def handle_cast({:change, fun}, state) do
    :ets.insert(@table, {:stats, fun.(:ets.lookup_element(@table, :stats, 2))})
    if pid = Process.whereis(Pyro.Studio.Agent), do: send(pid, :mcp_changed)
    {:noreply, state}
  end

  defp change(fun) do
    if Process.whereis(__MODULE__), do: GenServer.cast(__MODULE__, {:change, fun})
    :ok
  end

  defp empty, do: %{up?: false, clients: [], calls: 0, failed: 0, tools: %{}, last: nil}
end
