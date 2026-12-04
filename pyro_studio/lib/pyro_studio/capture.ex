defmodule Pyro.Studio.Capture do
  @moduledoc """
  Screenshots and DOM snapshots, taken by the Studio page in the developer's browser.

  Studio does not launch or drive a browser. The Studio page captures itself with
  the Screen Capture API and uploads the result. This GenServer connects the two sides:

    * **Capture agents.** Every connected Studio LiveView registers its pid as an agent.
      Its status is `"off"` until the developer clicks *Enable capture* and shares the tab,
      then `"on"`. When the shared track stops, the status is `"ended"`.
    * **Requests.** `request/3` registers a request with an id and a one-time token,
      sends it to one agent as `{:pyro_capture_request, request}` and waits.
      The agent's browser renders the cell in its capture stage and uploads the PNG
      or JSON to `POST /capture/:id` with the token. The upload controller calls
      `check/3` and `resolve/4`, which replies to the waiting caller.

  Screenshots need an agent with status `"on"`. Snapshots and accessibility audits
  (`:a11y`) need no permission, so any agent can answer them. Requests expire after `:capture_timeout` (default 20 s).
  """

  use GenServer

  @kinds [:screenshot, :snapshot, :a11y]
  @done_limit 256

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  # Agents

  @doc "Registers a process (normally a Studio LiveView) as a capture agent with status `\"off\"`."
  def register_agent(pid \\ self(), server \\ __MODULE__) do
    GenServer.call(server, {:register_agent, pid})
  end

  @doc """
  Updates an agent's capture status and details.
  `status` is `"off"`, `"on"` or `"ended"`. `info` holds what the browser reported,
  such as the crop method it supports.
  """
  def update_agent(pid \\ self(), status, info \\ %{}, server \\ __MODULE__)
      when status in ["off", "on", "ended"] do
    GenServer.call(server, {:update_agent, pid, status, info})
  end

  @doc "The registered agents, newest first."
  def agents(server \\ __MODULE__), do: GenServer.call(server, :agents)

  # Requests

  @doc """
  Asks a capture agent for a screenshot, a snapshot or an audit, and waits for the upload.

  `kind` is `:screenshot`, `:snapshot` or `:a11y`. `params` is a map that goes to the browser
  as is. Options: `:timeout` (ms, default `:capture_timeout`), `:server`.

  Returns `{:ok, %{png:, width:, height:, meta:}}` for a screenshot,
  `{:ok, map}` for a snapshot or an audit, or `{:error, reason}` with a reason that
  `Pyro.Studio.MCP.Tools.format_error/1` explains.
  """
  def request(kind, params, opts \\ []) when kind in @kinds and is_map(params) do
    server = Keyword.get(opts, :server, __MODULE__)
    timeout = Keyword.get_lazy(opts, :timeout, &default_timeout/0)

    if Application.get_env(:pyro_studio, :mcp_stdio) == true do
      {:error, :stdio_capture}
    else
      call_request(server, kind, params, timeout)
    end
  end

  defp call_request(server, kind, params, timeout) do
    GenServer.call(server, {:request, kind, params, timeout}, timeout + 5_000)
  catch
    :exit, {:timeout, _} -> {:error, {:capture_timeout, timeout}}
    :exit, {:noproc, _} -> {:error, :capture_not_started}
  end

  @doc """
  Checks that request `id` is pending and that `token` belongs to it.
  Returns `{:ok, kind}`, or `{:error, :not_found | :forbidden | :not_pending}`.
  """
  def check(id, token, server \\ __MODULE__), do: GenServer.call(server, {:check, id, token})

  @doc """
  Resolves a pending request with an upload and replies to the waiting caller.

  `payload` is `{:png, binary, meta}`, `{:json, map}` or `{:error, message}`.
  Returns `:ok` or the error of `check/3`.
  """
  def resolve(id, token, payload, server \\ __MODULE__) do
    GenServer.call(server, {:resolve, id, token, payload})
  end

  @doc "The ids of pending requests."
  def pending(server \\ __MODULE__), do: GenServer.call(server, :pending)

  @doc "The default request timeout in ms."
  def default_timeout, do: Application.get_env(:pyro_studio, :capture_timeout, 20_000)

  @doc "The largest upload in bytes."
  def max_bytes, do: Application.get_env(:pyro_studio, :capture_max_bytes, 25_000_000)

  # Server

  @impl true
  def init(_opts) do
    {:ok, %{agents: %{}, requests: %{}, done: %{}, done_order: :queue.new(), seq: 0}}
  end

  @impl true
  def handle_call({:register_agent, pid}, _from, state) do
    state =
      if Map.has_key?(state.agents, pid) do
        state
      else
        ref = Process.monitor(pid)
        agent = %{pid: pid, ref: ref, status: "off", info: %{}, seq: 0}
        put_agent(state, agent)
      end

    {:reply, :ok, state}
  end

  def handle_call({:update_agent, pid, status, info}, _from, state) do
    case state.agents[pid] do
      nil ->
        {:reply, {:error, :not_registered}, state}

      agent ->
        {:reply, :ok, put_agent(state, %{agent | status: status, info: info})}
    end
  end

  def handle_call(:agents, _from, state) do
    agents =
      state.agents
      |> Map.values()
      |> Enum.sort_by(& &1.seq, :desc)
      |> Enum.map(&Map.take(&1, [:pid, :status, :info]))

    {:reply, agents, state}
  end

  def handle_call({:request, kind, params, timeout}, from, state) do
    case pick_agent(state, kind) do
      {:ok, agent} ->
        id = random(12)
        token = random(24)
        timer = Process.send_after(self(), {:expire, id}, timeout)

        message =
          params
          |> Map.new(fn {k, v} -> {to_string(k), v} end)
          |> Map.merge(%{
            "id" => id,
            "token" => token,
            "kind" => to_string(kind),
            "upload" => "/capture/#{id}",
            "timeout" => timeout
          })

        send(agent.pid, {:pyro_capture_request, message})

        request = %{
          id: id,
          token: token,
          kind: kind,
          from: from,
          agent: agent.pid,
          timer: timer,
          timeout: timeout
        }

        {:noreply, put_in(state.requests[id], request)}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:check, id, token}, _from, state) do
    {:reply, do_check(state, id, token), state}
  end

  def handle_call({:resolve, id, token, payload}, _from, state) do
    case do_check(state, id, token) do
      {:ok, _kind} ->
        request = state.requests[id]
        GenServer.reply(request.from, result(request.kind, payload))
        {:reply, :ok, finish(state, request)}

      error ->
        {:reply, error, state}
    end
  end

  def handle_call(:pending, _from, state), do: {:reply, Map.keys(state.requests), state}

  @impl true
  def handle_info({:expire, id}, state) do
    case state.requests[id] do
      nil ->
        {:noreply, state}

      request ->
        GenServer.reply(request.from, {:error, {:capture_timeout, request.timeout}})
        {:noreply, finish(state, request)}
    end
  end

  def handle_info({:DOWN, _ref, :process, pid, _reason}, state) do
    {gone, requests} =
      Enum.split_with(state.requests, fn {_id, request} -> request.agent == pid end)

    state = %{state | agents: Map.delete(state.agents, pid), requests: Map.new(requests)}

    state =
      Enum.reduce(gone, state, fn {_id, request}, acc ->
        GenServer.reply(request.from, {:error, :agent_gone})
        finish(acc, request)
      end)

    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp put_agent(state, agent) do
    seq = state.seq + 1
    %{state | seq: seq, agents: Map.put(state.agents, agent.pid, %{agent | seq: seq})}
  end

  # The most recently updated agent wins: that is the tab the developer touched last.
  defp pick_agent(state, kind) do
    agents = state.agents |> Map.values() |> Enum.sort_by(& &1.seq, :desc)
    on = Enum.filter(agents, &(&1.status == "on"))

    cond do
      agents == [] -> {:error, :no_capture_agent}
      on != [] -> {:ok, hd(on)}
      kind in [:snapshot, :a11y] -> {:ok, hd(agents)}
      Enum.any?(agents, &(&1.status == "ended")) -> {:error, :capture_ended}
      true -> {:error, :capture_not_enabled}
    end
  end

  defp do_check(state, id, token) when is_binary(id) and is_binary(token) do
    case state.requests[id] do
      %{token: expected, kind: kind} ->
        if Plug.Crypto.secure_compare(expected, token),
          do: {:ok, kind},
          else: {:error, :forbidden}

      nil ->
        check_done(state.done[id], token)
    end
  end

  defp do_check(_state, _id, _token), do: {:error, :forbidden}

  defp check_done(nil, _token), do: {:error, :not_found}

  defp check_done(expected, token) do
    if secure?(expected, token), do: {:error, :not_pending}, else: {:error, :forbidden}
  end

  defp secure?(expected, token), do: Plug.Crypto.secure_compare(expected, token)

  defp finish(state, request) do
    Process.cancel_timer(request.timer)
    order = :queue.in(request.id, state.done_order)
    done = Map.put(state.done, request.id, request.token)

    {done, order} =
      if :queue.len(order) > @done_limit do
        {{:value, old}, order} = :queue.out(order)
        {Map.delete(done, old), order}
      else
        {done, order}
      end

    %{state | requests: Map.delete(state.requests, request.id), done: done, done_order: order}
  end

  defp result(_kind, {:error, message}), do: {:error, {:capture_failed, message}}

  defp result(:screenshot, {:png, png, meta}) do
    {width, height} = png_size(png)
    {:ok, %{png: png, width: width, height: height, meta: meta || %{}}}
  end

  defp result(kind, {:json, %{} = map}) when kind in [:snapshot, :a11y], do: {:ok, map}
  defp result(kind, _payload), do: {:error, {:capture_failed, "unexpected upload for #{kind}"}}

  defp random(bytes),
    do: bytes |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  @doc "Reads width and height from a PNG header, or `{0, 0}`."
  def png_size(<<137, 80, 78, 71, 13, 10, 26, 10, _::32, "IHDR", w::32, h::32, _::binary>>),
    do: {w, h}

  def png_size(_), do: {0, 0}

  @doc "True when the binary starts with the PNG signature."
  def png?(<<137, 80, 78, 71, 13, 10, 26, 10, _::binary>>), do: true
  def png?(_), do: false
end
