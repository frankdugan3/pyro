defmodule Pyro.Studio.Agent do
  @moduledoc """
  The coding agent that works on requests from Studio, over the Agent Client
  Protocol (ACP, `Arbor.ACP.Client`).

  Buttons in Studio (Fix, Review, Ask, annotations, new components, the plan
  actions) call `ask/3`. Studio starts the configured agent when the first
  request comes (or with `start/0`) and sends each request as a prompt. What
  the agent streams back (its messages and the tools it runs) is the
  request's transcript; the request is done when the prompt ends. When the
  agent asks for permission to run a tool, Studio shows the choices and waits
  for the developer (`permit/2`), unless `:permissions` answers for them.

  ## Sessions

  Each plan and each component has its own conversation with the agent: an
  ACP session, keyed `"plan:<path>"` or `"component:<module>"` (`"studio"`
  for requests of neither, see `session_key/1`). Studio opens a session when
  its first request runs and sends its requests one at a time; sessions run
  one request at a time between them too (`:max_running`), because they edit
  the same files.

    * `compact/1` asks the agent to compact a session's context (Claude
      Code's `/compact`); the agent also compacts on its own when the
      context fills up.
    * `clear_session/1` ends a session and removes its requests: the next
      request starts a new conversation.
    * The session ids are saved (`:sessions_path`), so after a restart of
      Studio or of the agent a session resumes its conversation, when the
      agent can resume sessions. A session that has been idle for
      `:idle_timeout` is closed in the agent, to free its process, and
      resumes on its next request.

  Subscribers of `subscribe/0` get `{:agent, state}` on every change.

  ## Configuration

  Any agent that speaks ACP works, directly or through an adapter:

      # An agent with a native ACP mode.
      config :pyro_studio, :agent, command: ["gemini", "--acp"]

      # Claude Code, Codex, Pi or ZCode through `arbor_acp_adapters`.
      config :pyro_studio, :agent,
        adapter: Arbor.ACP.Adapters.ClaudeSDK,
        adapter_opts: [cli_path: "/path/to/claude"]

  Options:

    * `:command` - the command (a list) of an agent that speaks ACP.
    * `:adapter` and `:adapter_opts` - an `Arbor.ACP.Adapter` and its options,
      for an agent with its own protocol. `:cwd` defaults to the workspace.
    * `:name` - the agent's name in Studio. Defaults to the command or adapter.
    * `:cwd` - the sessions' working directory. Defaults to the workspace:
      the parent directory of the component library.
    * `:permissions` - `:ask` (the default) shows each permission request in
      Studio; `:allow` allows each one once; `:deny` rejects each one.
    * `:mcp` - give the agent Studio's MCP server (default `true`). Claude
      Code takes it at launch, from a config file that Studio writes in the
      session directory (`.pyro-studio/mcp.json`, which ignores itself in
      git), so a sandbox that mounts only that directory still sees it;
      Codex and ZCode take it in the session with `trusted_mcp_servers`, and
      a native agent in the session when it advertises HTTP MCP.
    * `:mcp_config_path` - where to write Claude Code's MCP config file
      instead.
    * `:sessions_path` - where the session ids are saved (default
      `.pyro-studio/sessions.json` in `:cwd`); `false` saves nothing.
    * `:idle_timeout` - how long an idle session stays open in the agent, in
      milliseconds (default 15 minutes); `false` keeps it open.
    * `:max_running` - how many requests run at once, across sessions
      (default 1).
    * `:client_opts` - more `Arbor.ACP.Client.start_link/1` options.
  """

  use GenServer

  alias Arbor.ACP.Capabilities
  alias Arbor.ACP.Client
  alias Arbor.ACP.Types
  alias Pyro.Studio.Annotations

  require Logger

  @topic "agent"
  @table __MODULE__
  @max_entries 200
  @kinds ~w(fix review ask annotate create process_answers implement compact)a
  # A prompt can run for a long time; a permission waits for the developer.
  @prompt_timeout :timer.hours(2)
  @permission_timeout :timer.minutes(30)
  @idle_timeout :timer.minutes(15)
  @reconnected "Reconnected. The agent reports its MCP servers with the next request."
  # Adapters whose agents compact with `/compact`, before the agent lists its
  # commands.
  @compacting_adapters [
    Arbor.ACP.Adapters.ClaudeSDK,
    Arbor.ACP.Adapters.Codex,
    Arbor.ACP.Adapters.Pi
  ]

  defmodule Request do
    @moduledoc """
    One request from Studio. `session` is the key of its session.
    `transcript` holds what the agent sent back:
    `%{role: :agent | :tool, text:, status:, at:, id:}`. `permission` is the
    pending permission request, if any: `%{tool:, options: [%{id:, name:, kind:}]}`.
    `usage` is what the request cost, when the agent says:
    `%{tokens:, cost:}` (either may be `nil`).
    """
    defstruct [
      :id,
      :kind,
      :session,
      :usage,
      :component,
      :file,
      :text,
      :prompt,
      :at,
      :annotation_id,
      :permission,
      :stop_reason,
      meta: %{},
      status: "queued",
      transcript: []
    ]
  end

  defmodule Session do
    @moduledoc """
    A conversation with the agent. `id` is the agent's session id (`nil`
    until the first request opens it). `status` is `:new` (never opened),
    `:opening`, `:open` or `:idle` (saved, not open in the agent: it resumes
    on its next request). `usage` is the agent's last report of the context
    size (`%{used:, size:}`); `notice` says what Studio could not do, such as
    resume the conversation.
    """
    #
    # `usage` is the context size (`%{used:, size:}`, either may be `nil`) and
    # `cost` the conversation's cost in USD, when the agent reports them.
    # `mcp` is the agent's own report of its MCP servers
    # (`[%{name:, status:}]`, `nil` until it reports) and `studio_tools` the
    # number of Studio's MCP tools it has. `native_id` is the agent's own id
    # of the conversation (Claude Code's session id).
    defstruct [
      :key,
      :id,
      :native_id,
      :usage,
      :cost,
      :mcp,
      :studio_tools,
      :notice,
      :idle_ref,
      status: :new,
      greeted?: false
    ]
  end

  # Client --------------------------------------------------------------------

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Subscribes the caller to state changes: `{:agent, state}`."
  def subscribe, do: Phoenix.PubSub.subscribe(Pyro.Studio.PubSub, @topic)

  @doc """
  The current state, without waiting for the agent:
  `%{configured?:, name:, status:, error:, queued:, compact?:, requests: [...],
  sessions: %{key => %{status:, usage:, notice:, busy?:}}}`. `status` is
  `:off`, `:starting`, `:ready` or `:failed`; `compact?` is whether the
  agent can compact a session.
  """
  def state do
    case :ets.whereis(@table) do
      :undefined -> empty_state()
      _ -> :ets.lookup_element(@table, :state, 2)
    end
  end

  @doc """
  The session key of a request: `:session` if given, else
  `"component:<module>"` for a `:component`, `"plan:<path>"` for a `:file`
  in `plans/`, and `"studio"` otherwise.
  """
  def session_key(opts) do
    cond do
      opts[:session] ->
        opts[:session]

      opts[:component] ->
        "component:" <> opts[:component]

      match?("plans/" <> _, opts[:file]) ->
        "plan:" <> String.replace_prefix(opts[:file], "plans/", "")

      true ->
        "studio"
    end
  end

  @doc """
  Sends a request to the agent. `kind` is `:fix`, `:review`, `:ask`,
  `:annotate` or `:create` (from a component page), or `:process_answers` or
  `:implement` (from a plan). Options: `:component` (module name), `:file`,
  `:session` (instead of the key from `session_key/1`), `:annotation_id`
  (the transcript also goes to `Pyro.Studio.Annotations`) and `:meta` (more
  request attributes, such as `%{story: "default"}`).

  Returns `{:ok, request_id}`, or `{:error, :not_configured}` when there is
  no agent.
  """
  def ask(kind, text, opts \\ []) when kind in @kinds and is_binary(text),
    do: GenServer.call(__MODULE__, {:ask, kind, text, opts})

  @doc """
  Asks the agent to compact the context of a session. It is a request like
  the others (kind `:compact`). Returns `{:ok, request_id}`, or
  `{:error, :no_session}` when the session has no conversation yet.
  """
  def compact(key), do: GenServer.call(__MODULE__, {:compact, key})

  @doc """
  Ends a session: the agent closes it, and its requests are removed. The
  next request of the key starts a new conversation. Returns
  `{:error, :busy}` while one of its requests is queued or running.
  """
  def clear_session(key), do: GenServer.call(__MODULE__, {:clear_session, key})

  @doc """
  Reconnects a session to the MCP servers: the agent closes the session and
  resumes it in a new process, which connects to them again. The
  conversation is kept. Returns `{:error, :busy}` while a request of the
  session runs, and `{:error, :cannot_resume}` when the agent cannot resume
  sessions.
  """
  def reconnect(key), do: GenServer.call(__MODULE__, {:reconnect, key})

  @doc "Starts the agent now, if it is not running."
  def start, do: GenServer.cast(__MODULE__, :start)

  @doc """
  Stops the agent and starts it again. Running requests fail; the sessions
  resume their conversations.
  """
  def restart, do: GenServer.cast(__MODULE__, :restart)

  @doc """
  Cancels a request: a queued one is never sent; a running one is cancelled
  in the agent.
  """
  def cancel(request_id), do: GenServer.call(__MODULE__, {:cancel, request_id})

  @doc "Answers the pending permission request of a request with one of its option ids."
  def permit(request_id, option_id),
    do: GenServer.call(__MODULE__, {:permit, request_id, option_id})

  @doc "Stops the agent. A running request fails; queued ones wait for the next start."
  def stop, do: GenServer.call(__MODULE__, :stop)

  @doc false
  # For tests: stops the agent and forgets every session and request.
  def reset, do: GenServer.call(__MODULE__, :reset)

  @doc false
  # From `Pyro.Studio.Agent.Handler`: waits for the developer's choice.
  def permission(session_id, tool_call, options),
    do:
      GenServer.call(
        __MODULE__,
        {:permission, session_id, tool_call, options},
        @permission_timeout
      )

  @doc "The configuration, with its defaults."
  def config do
    config = Application.get_env(:pyro_studio, :agent, [])
    library = Application.get_env(:pyro_studio, :library_path, File.cwd!())

    config
    |> Keyword.put_new(:cwd, Path.expand("..", library))
    |> Keyword.put_new(:permissions, :ask)
    |> Keyword.put_new(:mcp, true)
    |> Keyword.put_new(:idle_timeout, @idle_timeout)
    |> Keyword.put_new(:max_running, 1)
  end

  @doc "Whether an agent is configured."
  def configured?(config \\ config()),
    do: Keyword.has_key?(config, :command) or Keyword.has_key?(config, :adapter)

  # Server --------------------------------------------------------------------

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)
    :ets.new(@table, [:named_table, :protected, read_concurrency: true])

    s = %{
      fixed_config: Keyword.get(opts, :config),
      config: Keyword.get_lazy(opts, :config, &config/0),
      status: :off,
      error: nil,
      client: nil,
      caps: %{},
      commands: MapSet.new(),
      starting: nil,
      sessions: %{},
      # Task ref => session key, for the tasks that open sessions.
      opening: %{},
      # Request id => prompt task.
      running: %{},
      queue: [],
      requests: [],
      permissions: %{}
    }

    {:ok, s |> load_sessions() |> publish()}
  end

  @impl true
  def handle_call({:ask, kind, text, opts}, _from, s) do
    s = refresh(s)

    if configured?(s.config) do
      {id, s} = enqueue(s, request(kind, text, opts))
      {:reply, {:ok, id}, s |> ensure_started() |> next() |> publish()}
    else
      {:reply, {:error, :not_configured}, publish(s)}
    end
  end

  def handle_call({:compact, key}, _from, s) do
    s = refresh(s)

    case s.sessions[key] do
      %Session{id: id} when is_binary(id) ->
        {rid, s} = enqueue(s, request(:compact, "/compact", session: key))
        {:reply, {:ok, rid}, s |> ensure_started() |> next() |> publish()}

      _ ->
        {:reply, {:error, :no_session}, s}
    end
  end

  def handle_call({:clear_session, key}, _from, s) do
    if busy?(s, key) or Enum.any?(s.queue, &(request!(s, &1).session == key)) do
      {:reply, {:error, :busy}, s}
    else
      case s.sessions[key] do
        %Session{status: :open, id: id} -> close_in_agent(s, id)
        _ -> :ok
      end

      s = %{
        s
        | sessions: Map.delete(s.sessions, key),
          requests: Enum.reject(s.requests, &(&1.session == key))
      }

      {:reply, :ok, s |> save_sessions() |> publish()}
    end
  end

  def handle_call({:reconnect, key}, _from, s) do
    case s.sessions[key] do
      %Session{id: id, status: status} = session
      when is_binary(id) and status in [:open, :idle] ->
        cond do
          busy?(s, key) ->
            {:reply, {:error, :busy}, s}

          not resumable?(s) or (status == :open and not idle_closable?(s)) ->
            {:reply, {:error, :cannot_resume}, s}

          true ->
            s =
              put_session(s, %{
                session
                | mcp: nil,
                  studio_tools: nil,
                  notice: @reconnected
              })

            s = if s.status == :ready, do: open_session(s, key, status == :open), else: s
            {:reply, :ok, publish(s)}
        end

      _ ->
        {:reply, {:error, :no_session}, s}
    end
  end

  def handle_call({:cancel, id}, _from, s) do
    s =
      cond do
        id in s.queue ->
          %{s | queue: List.delete(s.queue, id)} |> update(id, &%{&1 | status: "cancelled"})

        Map.has_key?(s.running, id) ->
          session = s.sessions[request!(s, id).session]
          Client.cancel(s.client, session.id)
          s |> deny_pending(id) |> update(id, &%{&1 | status: "cancelling"})

        true ->
          s
      end

    {:reply, :ok, publish(s)}
  end

  def handle_call({:permit, id, option_id}, _from, s) do
    case Map.pop(s.permissions, id) do
      {{from, _options}, permissions} ->
        GenServer.reply(from, {:ok, %{"outcome" => "selected", "optionId" => option_id}})
        s = %{s | permissions: permissions} |> update(id, &%{&1 | permission: nil})
        {:reply, :ok, publish(s)}

      {nil, _} ->
        {:reply, {:error, :no_permission_request}, s}
    end
  end

  def handle_call(:stop, _from, s),
    do: {:reply, :ok, s |> stop_client() |> refresh() |> publish()}

  def handle_call(:reset, _from, s) do
    s = %{stop_client(s) | sessions: %{}, requests: [], queue: [], commands: MapSet.new()}
    {:reply, :ok, s |> refresh() |> publish()}
  end

  def handle_call({:permission, sid, tool_call, options}, from, s) do
    options = Enum.map(options, &%{id: &1["optionId"], name: &1["name"], kind: &1["kind"]})

    case {running_request(s, sid), s.config[:permissions]} do
      {nil, _} ->
        {:reply, {:ok, %{"outcome" => "cancelled"}}, s}

      {_, policy} when policy in [:allow, :deny] ->
        kind =
          if policy == :allow,
            do: ~w(allow_once allow_always),
            else: ~w(reject_once reject_always)

        option = Enum.find(options, &(&1.kind in kind))

        outcome =
          if option,
            do: %{"outcome" => "selected", "optionId" => option.id},
            else: %{"outcome" => "cancelled"}

        {:reply, {:ok, outcome}, s}

      {id, :ask} ->
        permission = %{tool: tool_title(tool_call), options: options}
        s = %{s | permissions: Map.put(s.permissions, id, {from, options})}
        {:noreply, s |> update(id, &%{&1 | permission: permission}) |> publish()}
    end
  end

  @impl true
  def handle_cast(:start, s), do: {:noreply, s |> refresh() |> ensure_started() |> publish()}

  def handle_cast(:restart, s) do
    s = stop_client(s)
    {:noreply, s |> refresh() |> ensure_started() |> publish()}
  end

  @impl true
  # The connection task: the client and the agent's capabilities, or an error.
  def handle_info({ref, result}, %{starting: %Task{ref: ref}} = s) do
    Process.demonitor(ref, [:flush])

    s =
      case result do
        {:ok, client, caps} ->
          Process.link(client)
          %{s | starting: nil, client: client, caps: caps, status: :ready, error: nil}

        {:error, reason} ->
          Logger.warning("Pyro Studio could not start the agent: #{inspect(reason)}")
          fail_queue(%{s | starting: nil, status: :failed, error: describe(reason)})
      end

    {:noreply, s |> next() |> publish()}
  end

  # A session task: the session is open, or it could not be opened.
  def handle_info({ref, result}, s) when is_map_key(s.opening, ref) do
    Process.demonitor(ref, [:flush])
    {key, opening} = Map.pop(s.opening, ref)
    s = %{s | opening: opening}
    session = s.sessions[key]

    s =
      case result do
        {:ok, id, :resumed} ->
          s
          |> put_session(%{session | id: id, status: :open, notice: kept_notice(session)})
          |> read_context(key)

        {:ok, id, {:new, reason}} ->
          notice =
            if reason,
              do:
                "Could not resume the earlier conversation (#{describe(reason)}); this is a new one."

          s
          |> put_session(%Session{key: key, id: id, status: :open, notice: notice})
          |> save_sessions()

        {:error, reason} ->
          s
          |> put_session(%{session | status: if(session.id, do: :idle, else: :new)})
          |> fail_session(key, "the agent could not open the session: #{describe(reason)}")
      end

    {:noreply, s |> next() |> publish()}
  end

  # A prompt ended.
  def handle_info({ref, result}, s) when is_reference(ref) do
    case Enum.find(s.running, fn {_, task} -> task.ref == ref end) do
      {id, _task} ->
        Process.demonitor(ref, [:flush])

        {status, reason} =
          case result do
            {:ok, %{"stopReason" => "cancelled"}} -> {"cancelled", "cancelled"}
            {:ok, %{"stopReason" => reason}} -> {"done", reason}
            {:ok, _} -> {"done", nil}
            {:error, error} -> {"failed", describe(error)}
          end

        s =
          s
          |> record_usage(id, result)
          |> finish_running(id, status, reason)
          |> read_context(request!(s, id).session)

        {:noreply, s |> next() |> publish()}

      nil ->
        {:noreply, s}
    end
  end

  def handle_info({:DOWN, ref, :process, _, reason}, %{starting: %Task{ref: ref}} = s),
    do:
      {:noreply,
       %{s | starting: nil, status: :failed, error: describe(reason)} |> fail_queue() |> publish()}

  def handle_info({:DOWN, ref, :process, _, reason}, s) when is_map_key(s.opening, ref) do
    {key, opening} = Map.pop(s.opening, ref)
    session = s.sessions[key]

    s =
      %{s | opening: opening}
      |> put_session(%{session | status: if(session.id, do: :idle, else: :new)})
      |> fail_session(key, "the agent could not open the session: #{describe(reason)}")

    {:noreply, s |> next() |> publish()}
  end

  def handle_info({:DOWN, ref, :process, _, reason}, s) do
    case Enum.find(s.running, fn {_, task} -> task.ref == ref end) do
      {id, _} ->
        {:noreply, s |> finish_running(id, "failed", describe(reason)) |> next() |> publish()}

      nil ->
        {:noreply, s}
    end
  end

  # The agent went away: its sessions are no longer open.
  def handle_info({:EXIT, client, reason}, %{client: client} = s) when client != nil do
    Logger.warning("Pyro Studio's agent stopped: #{inspect(reason)}")
    s = %{s | client: nil, status: :failed, error: describe(reason)} |> close_sessions()
    {:noreply, publish(s)}
  end

  def handle_info({:EXIT, _pid, _reason}, s), do: {:noreply, s}

  # An idle session is closed in the agent; it resumes on its next request.
  def handle_info({:idle, key, ref}, s) do
    case s.sessions[key] do
      %Session{status: :open, idle_ref: ^ref, id: id} = session ->
        if busy?(s, key) or not idle_closable?(s) do
          {:noreply, s}
        else
          close_in_agent(s, id)
          {:noreply, s |> put_session(%{session | status: :idle, idle_ref: nil}) |> publish()}
        end

      _ ->
        {:noreply, s}
    end
  end

  # The context and cost from the agent's own log (`read_context/2`).
  def handle_info({:context, key, native_id, info}, s) do
    case s.sessions[key] do
      %Session{native_id: ^native_id} = session ->
        usage = %{used: info.used, size: session.usage && session.usage.size}
        cost = info.cost || session.cost
        {:noreply, s |> put_session(%{session | usage: usage, cost: cost}) |> publish()}

      _ ->
        {:noreply, s}
    end
  end

  # Studio's MCP server served something (`Pyro.Studio.MCP.Stats`).
  def handle_info(:mcp_changed, s), do: {:noreply, publish(s)}

  def handle_info({:agent_update, sid, update}, s) do
    {:noreply, s |> apply_session_update(sid, update) |> publish()}
  end

  def handle_info(_msg, s), do: {:noreply, s}

  @impl true
  def terminate(_reason, s) do
    stop_client(s)
    :ok
  end

  # Starting ------------------------------------------------------------------

  # Reads the configuration again while no agent runs, so a changed config
  # takes effect at the next start.
  defp refresh(%{status: status, fixed_config: nil} = s) when status in [:off, :failed],
    do: load_sessions(%{s | config: config()})

  defp refresh(s), do: s

  defp ensure_started(%{status: status} = s) when status in [:starting, :ready], do: s

  defp ensure_started(s) do
    if configured?(s.config) do
      config = s.config
      agent = self()

      task =
        Task.Supervisor.async_nolink(Pyro.Studio.TaskSupervisor, fn -> connect(config, agent) end)

      %{s | starting: task, status: :starting, error: nil}
    else
      s
    end
  end

  # Runs in a task: starts the client (linked to the agent server, which
  # takes it over) and returns it with the agent's capabilities.
  defp connect(config, agent) do
    with :ok <- await_mcp(config),
         {:ok, client} <- start_client(config, agent) do
      Process.unlink(client)

      caps =
        case Client.agent_capabilities(client) do
          {:ok, caps} when is_map(caps) -> caps
          caps when is_map(caps) -> caps
          _ -> %{}
        end

      {:ok, client, caps}
    end
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  # An agent that takes Studio's MCP server connects to it when it starts
  # (Claude Code does, and does not retry a server that was down), so it
  # starts only once the server takes connections.
  defp await_mcp(config) do
    if config[:mcp] and Application.get_env(:pyro_studio, :mcp_http) == true and
         Pyro.Studio.Web.Endpoint.config(:server) do
      Pyro.Studio.MCP.Stats.await_ready(mcp_url(), Keyword.get(config, :mcp_timeout, 30_000))
    else
      :ok
    end
  end

  defp start_client(config, agent) do
    opts =
      [
        client_info: %{"name" => "pyro-studio", "version" => "0.1.0"},
        handler: Pyro.Studio.Agent.Handler,
        handler_opts: [agent: agent],
        # Studio serves no files or terminals: the agent uses its own tools.
        capabilities: %{},
        pending_request_timeout: @prompt_timeout,
        handler_request_timeout: @permission_timeout
      ] ++ transport_opts(config) ++ Keyword.get(config, :client_opts, [])

    Client.start_link(opts)
  end

  defp transport_opts(config) do
    case config[:adapter] do
      nil ->
        [command: config[:command]]

      adapter ->
        adapter_opts =
          config
          |> Keyword.get(:adapter_opts, [])
          |> Keyword.put_new(:cwd, config[:cwd])
          |> launch_mcp(adapter, config)

        [transport_mod: Arbor.ACP.AdapterTransport, adapter: adapter, adapter_opts: adapter_opts]
    end
  end

  # Claude Code reads its MCP servers when it starts; Codex and ZCode accept a
  # session server only when the adapter trusts that exact descriptor.
  defp launch_mcp(opts, adapter, config) do
    cond do
      not config[:mcp] ->
        opts

      adapter == Arbor.ACP.Adapters.ClaudeSDK ->
        path = write_mcp_config(config)
        Keyword.update(opts, :mcp_config_path, path, &(List.wrap(&1) ++ [path]))

      adapter in [Arbor.ACP.Adapters.Codex, Arbor.ACP.Adapters.ZCode] ->
        Keyword.update(opts, :trusted_mcp_servers, [mcp_server()], &[mcp_server() | &1])

      true ->
        opts
    end
  end

  # Claude Code's MCP config file for Studio's server. It lives in the
  # session directory, not in the temp directory where the adapter would put
  # `:mcp_servers`, so an agent in a sandbox that mounts only its working
  # directory (with its own /tmp) still reads it. The directory ignores
  # itself in git.
  @doc false
  def write_mcp_config(config) do
    path = config[:mcp_config_path] || Path.join([config[:cwd], ".pyro-studio", "mcp.json"])
    ensure_dir(path)
    servers = %{"mcpServers" => %{"pyro-studio" => %{"type" => "http", "url" => mcp_url()}}}
    File.write!(path, Jason.encode!(servers, pretty: true) <> "\n")
    path
  end

  defp ensure_dir(path) do
    dir = Path.dirname(path)
    File.mkdir_p!(dir)

    if Path.basename(dir) == ".pyro-studio",
      do: File.write!(Path.join(dir, ".gitignore"), "*\n")
  end

  defp session_opts(config, caps) do
    http? = get_in(caps, ["mcpCapabilities", "http"]) == true

    if config[:mcp] and http? and config[:adapter] != Arbor.ACP.Adapters.ClaudeSDK,
      do: [mcp_servers: [mcp_server()]],
      else: []
  end

  defp mcp_server, do: Types.http_mcp_server("pyro-studio", mcp_url())

  defp mcp_url,
    do:
      String.trim_trailing(
        Application.get_env(:pyro_studio, :studio_url, "http://127.0.0.1:4242"),
        "/"
      ) <> "/mcp"

  defp stop_client(s) do
    if s.starting, do: Task.shutdown(s.starting, :brutal_kill)
    Enum.each(Map.keys(s.opening), &Process.demonitor(&1, [:flush]))

    if s.client do
      Process.unlink(s.client)
      Client.stop(s.client)
    end

    s = Enum.reduce(Map.keys(s.permissions), s, &deny_pending(&2, &1))

    s =
      Enum.reduce(s.running, s, fn {id, task}, s ->
        Task.shutdown(task, :brutal_kill)
        update(s, id, &finish(&1, "failed", "the agent was restarted"))
      end)

    %{s | client: nil, starting: nil, running: %{}, status: :off} |> close_sessions()
  catch
    :exit, _ ->
      %{s | client: nil, starting: nil, running: %{}, status: :off} |> close_sessions()
  end

  # Sessions ------------------------------------------------------------------

  # Opens the session of `key` in a task: resumes its conversation when it
  # has one and the agent can, or starts a new one.
  # `reconnect?` closes the session in the agent first, so it resumes in a
  # new process (which connects to the MCP servers again).
  defp open_session(s, key, reconnect? \\ false) do
    session = s.sessions[key] || %Session{key: key}
    {client, caps, config} = {s.client, s.caps, s.config}

    task =
      Task.Supervisor.async_nolink(Pyro.Studio.TaskSupervisor, fn ->
        if reconnect? and session.id, do: Client.close_session(client, session.id)
        open(client, caps, config, session.id)
      end)

    %{s | opening: Map.put(s.opening, task.ref, key)}
    |> put_session(%{session | status: :opening})
  end

  defp open(client, caps, config, id) do
    cwd = config[:cwd]
    opts = session_opts(config, caps)

    resumed =
      cond do
        is_nil(id) ->
          nil

        Capabilities.supported?(caps, :session_resume) ->
          Client.resume_session(client, id, cwd, opts)

        Capabilities.supported?(caps, :load_session) ->
          Client.load_session(client, id, cwd, opts)

        true ->
          {:error, "the agent cannot resume sessions"}
      end

    case resumed do
      {:ok, _} ->
        {:ok, id, :resumed}

      other ->
        reason = with {:error, reason} <- other, do: reason

        case Client.new_session(client, cwd, opts) do
          {:ok, %{"sessionId" => new}} -> {:ok, new, {:new, reason}}
          {:error, reason} -> {:error, reason}
        end
    end
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp close_in_agent(%{client: client, caps: caps}, id) when is_pid(client) and is_binary(id) do
    if Capabilities.supported?(caps, :session_close) do
      Task.Supervisor.start_child(Pyro.Studio.TaskSupervisor, fn ->
        Client.close_session(client, id)
      end)
    end

    :ok
  end

  defp close_in_agent(_s, _id), do: :ok

  # Closing an idle session frees the agent's process; it is only worth it
  # when the session can be resumed afterwards.
  defp idle_closable?(s),
    do: Capabilities.supported?(s.caps, :session_close) and resumable?(s)

  # Before the agent has started, its capabilities are unknown; a session
  # with an id is taken to resume, as it does after a restart.
  defp resumable?(%{caps: caps}) when caps == %{}, do: true

  defp resumable?(s),
    do:
      Capabilities.supported?(s.caps, :session_resume) or
        Capabilities.supported?(s.caps, :load_session)

  # A resumed session keeps only the reconnect notice: the agent reports its
  # MCP servers with the next request.
  defp kept_notice(%Session{notice: @reconnected}), do: @reconnected
  defp kept_notice(_session), do: nil

  # The agent stopped: open sessions resume on their next request.
  defp close_sessions(s) do
    sessions =
      Map.new(s.sessions, fn {key, session} ->
        status = if session.id, do: :idle, else: :new
        {key, %{session | status: status, idle_ref: nil}}
      end)

    %{s | sessions: sessions, opening: %{}}
  end

  defp put_session(s, %Session{key: key} = session),
    do: %{s | sessions: Map.put(s.sessions, key, session)}

  defp session_by_id(s, sid), do: Enum.find_value(s.sessions, fn {_, x} -> x.id == sid && x end)

  # Whether a request of the session runs, or the session is being opened.
  defp busy?(s, key),
    do:
      key in Map.values(s.opening) or
        Enum.any?(Map.keys(s.running), &(request!(s, &1).session == key))

  defp running_request(s, sid) do
    with %Session{key: key} <- session_by_id(s, sid) do
      Enum.find(Map.keys(s.running), &(request!(s, &1).session == key))
    end
  end

  defp schedule_idle(s, key) do
    with %Session{} = session <- s.sessions[key],
         timeout when is_integer(timeout) <- s.config[:idle_timeout] do
      ref = make_ref()
      Process.send_after(self(), {:idle, key, ref}, timeout)
      put_session(s, %{session | idle_ref: ref})
    else
      _ -> s
    end
  end

  # The saved session ids: `%{key => %{"id" => id, "greeted" => bool}}`
  # under the agent's name, so another agent does not resume them.
  defp sessions_path(config) do
    case config[:sessions_path] do
      false -> nil
      nil -> config[:cwd] && Path.join([config[:cwd], ".pyro-studio", "sessions.json"])
      path -> path
    end
  end

  defp load_sessions(s) do
    path = sessions_path(s.config)

    saved =
      with path when is_binary(path) <- path,
           {:ok, body} <- File.read(path),
           {:ok, %{} = all} <- Jason.decode(body),
           %{} = saved <- all[name(s.config)] do
        saved
      else
        _ -> %{}
      end

    sessions =
      Enum.reduce(saved, s.sessions, fn
        {key, %{"id" => id} = entry}, acc when is_binary(id) ->
          Map.put_new(acc, key, %Session{
            key: key,
            id: id,
            status: :idle,
            greeted?: entry["greeted"] == true
          })

        _, acc ->
          acc
      end)

    %{s | sessions: sessions}
  end

  defp save_sessions(s) do
    with path when is_binary(path) <- sessions_path(s.config) do
      all =
        with {:ok, body} <- File.read(path),
             {:ok, %{} = all} <- Jason.decode(body) do
          all
        else
          _ -> %{}
        end

      mine =
        for {key, %Session{id: id} = x} <- s.sessions,
            is_binary(id),
            into: %{},
            do: {key, %{"id" => id, "greeted" => x.greeted?}}

      ensure_dir(path)
      File.write!(path, Jason.encode!(Map.put(all, name(s.config), mine), pretty: true) <> "\n")
    end

    s
  rescue
    error ->
      Logger.warning("Pyro Studio could not save the agent sessions: #{Exception.message(error)}")
      s
  end

  # Prompts -------------------------------------------------------------------

  defp enqueue(s, request) do
    s = %{
      s
      | requests: Enum.take([request | s.requests], @max_entries),
        queue: s.queue ++ [request.id]
    }

    {request.id, s}
  end

  # Starts the next queued request whose session is free, while fewer than
  # `:max_running` requests run (opening a session counts as running).
  defp next(%{status: :ready} = s) do
    if map_size(s.running) + map_size(s.opening) >= max(s.config[:max_running] || 1, 1) do
      s
    else
      case Enum.find(s.queue, &(not busy?(s, request!(s, &1).session))) do
        nil ->
          s

        id ->
          key = request!(s, id).session

          case s.sessions[key] do
            %Session{status: :open} -> s |> send_prompt(id) |> next()
            _ -> s |> open_session(key) |> next()
          end
      end
    end
  end

  defp next(s), do: s

  defp send_prompt(s, id) do
    request = request!(s, id)
    session = s.sessions[request.session]
    text = prompt_text(request, session.greeted?)
    {client, sid} = {s.client, session.id}

    task =
      Task.Supervisor.async_nolink(Pyro.Studio.TaskSupervisor, fn ->
        Client.prompt(client, sid, text, timeout: @prompt_timeout)
      end)

    if request.annotation_id, do: Annotations.agent_delivered(request.annotation_id, id)

    greeted? = session.greeted? or request.kind != :compact

    %{s | queue: List.delete(s.queue, id), running: Map.put(s.running, id, task)}
    |> put_session(%{session | greeted?: greeted?, idle_ref: nil})
    |> then(&if(greeted? != session.greeted?, do: save_sessions(&1), else: &1))
    |> update(id, &%{&1 | status: "working", prompt: text})
  end

  defp finish_running(s, id, status, reason) do
    s =
      %{s | running: Map.delete(s.running, id)}
      |> deny_pending(id)
      |> update(id, &finish(&1, status, reason))

    request = request!(s, id)

    if request.annotation_id,
      do: Annotations.agent_reply(request.annotation_id, final_reply(request))

    schedule_idle(s, request.session)
  end

  defp fail_queue(s) do
    Enum.reduce(s.queue, %{s | queue: []}, fn id, s ->
      update(s, id, &finish(&1, "failed", "the agent did not start: #{s.error}"))
    end)
  end

  defp fail_session(s, key, reason) do
    {failed, queue} = Enum.split_with(s.queue, &(request!(s, &1).session == key))

    Enum.reduce(failed, %{s | queue: queue}, fn id, s ->
      update(s, id, &finish(&1, "failed", reason))
    end)
  end

  # The first prompt of a session says what Studio is; every prompt carries
  # the request's attributes. A compaction is the agent's own command.
  defp prompt_text(%Request{kind: :compact, text: text}, _greeted?), do: text

  defp prompt_text(request, greeted?) do
    attrs =
      [
        kind: request.kind,
        request_id: request.id,
        component: request.component,
        file: request.file
      ]
      |> Kernel.++(Map.to_list(request.meta || %{}))
      |> Enum.reject(fn {_, v} -> is_nil(v) end)
      |> Enum.map_join(" ", fn {k, v} -> ~s(#{k}="#{v}") end)

    intro =
      if greeted?,
        do: "",
        else: """
        You are working for a developer in Pyro Studio, the previewer of a Pyro component \
        library. Requests come from its buttons, one at a time, as <studio-request> blocks. \
        This conversation is about one #{subject(request.session)}. Use the pyro-studio MCP \
        tools to look at components and edit them. For an annotation, get_annotation gives \
        its context and image; resolve_annotation or dismiss_annotation closes it. End each \
        request with a short answer for the developer.

        """

    intro <> "<studio-request #{attrs}>\n#{request.text}\n</studio-request>"
  end

  defp subject("plan:" <> path), do: "plan (plans/#{path})"
  defp subject("component:" <> module), do: "component (#{module})"
  defp subject(_), do: "component library"

  # Usage ---------------------------------------------------------------------

  defp mcp_servers(servers) when is_list(servers) do
    for %{"name" => name} = server <- servers,
        do: %{name: name, status: server["status"] || "unknown"}
  end

  defp mcp_servers(_servers), do: nil

  defp studio_tools(tools) when is_list(tools),
    do: Enum.count(tools, &(is_binary(&1) and String.starts_with?(&1, "mcp__pyro-studio__")))

  defp studio_tools(_tools), do: nil

  # What a request cost, from the prompt's result: ACP's `usage` (Claude's
  # adapter sums the turn's model calls) and Claude's cost in USD.
  defp record_usage(s, id, {:ok, %{} = result}) do
    tokens =
      case result["usage"] do
        %{"totalTokens" => total} when is_integer(total) ->
          total

        %{} = usage ->
          usage |> Map.values() |> Enum.filter(&is_integer/1) |> Enum.sum()

        _ ->
          nil
      end

    cost = get_in(result, ["_meta", "ex_mcp", "claude_sdk", "totalCostUsd"])
    cost = if is_number(cost), do: cost

    if tokens || cost do
      request = request!(s, id)
      s = update(s, id, &%{&1 | usage: %{tokens: tokens, cost: cost}})

      # Without a log to read it from, the conversation's cost adds up.
      case s.sessions[request.session] do
        %Session{} = session when is_number(cost) ->
          if claude_log?(s),
            do: s,
            else: put_session(s, %{session | cost: (session.cost || 0) + cost})

        _ ->
          s
      end
    else
      s
    end
  end

  defp record_usage(s, _id, _result), do: s

  # Claude Code's log of the conversation, where the adapter runs it with
  # a known config directory.
  defp claude_log?(s),
    do: s.config[:adapter] == Arbor.ACP.Adapters.ClaudeSDK and claude_config_dir(s) != nil

  defp claude_config_dir(s) do
    get_in(s.config, [:adapter_opts, :claude_config_dir]) ||
      get_in(s.config, [:adapter_opts, :env, "CLAUDE_CONFIG_DIR"])
  end

  # Reads the session's context size and cost from Claude Code's log, in a
  # task; the result comes back as `{:context, key, native_id, info}`.
  defp read_context(s, key) do
    with true <- claude_log?(s),
         %Session{} = session <- s.sessions[key],
         native_id when is_binary(native_id) <- session.native_id || session.id,
         path when is_binary(path) <-
           Pyro.Studio.Agent.ClaudeLog.path(claude_config_dir(s), s.config[:cwd], native_id) do
      agent = self()

      Task.Supervisor.start_child(Pyro.Studio.TaskSupervisor, fn ->
        case Pyro.Studio.Agent.ClaudeLog.read(path) do
          nil -> :ok
          info -> send(agent, {:context, key, native_id, info})
        end
      end)

      put_session(s, %{session | native_id: native_id})
    else
      _ -> s
    end
  end

  # Transcript ----------------------------------------------------------------

  defp apply_session_update(
         s,
         sid,
         %{"sessionUpdate" => "usage_update", "used" => used, "size" => size}
       ) do
    case session_by_id(s, sid) do
      %Session{} = session ->
        # Claude's adapter sums a turn's model calls into `used`; the
        # context comes from its log instead (`read_context/2`).
        used =
          if claude_log?(s),
            do: session.usage && session.usage.used,
            else: used

        put_session(s, %{session | usage: %{used: used, size: size}})

      _ ->
        s
    end
  end

  # Claude Code's report when it starts a session: its id, its MCP servers
  # and its tools.
  defp apply_session_update(s, sid, %{"sessionUpdate" => "session_info_update"} = u) do
    s =
      case {session_by_id(s, sid), get_in(u, ["_meta", "ex_mcp", "claude_sdk"])} do
        {%Session{} = session, %{"status" => "initialized"} = info} ->
          put_session(s, %{
            session
            | native_id: info["sessionId"] || session.native_id,
              mcp: mcp_servers(info["mcpServers"]) || session.mcp,
              notice: if(session.notice == @reconnected, do: nil, else: session.notice),
              studio_tools: studio_tools(info["tools"]) || session.studio_tools
          })

        _ ->
          s
      end

    case running_request(s, sid) do
      nil -> s
      id -> update(s, id, &apply_update(&1, u))
    end
  end

  defp apply_session_update(s, _sid, %{"sessionUpdate" => "available_commands_update"} = u) do
    names = for %{"name" => name} <- u["availableCommands"] || [], do: name
    %{s | commands: MapSet.union(s.commands, MapSet.new(names))}
  end

  defp apply_session_update(s, sid, update) do
    case running_request(s, sid) do
      nil -> s
      id -> update(s, id, &apply_update(&1, update))
    end
  end

  defp apply_update(r, %{"sessionUpdate" => "agent_message_chunk", "content" => %{"text" => text}}),
       do: append_message(r, text)

  defp apply_update(r, %{"sessionUpdate" => "tool_call", "toolCallId" => tid} = u) do
    entry = %{
      role: :tool,
      id: tid,
      text: u["title"] || "Tool",
      status: u["status"] || "pending",
      at: now()
    }

    %{r | transcript: r.transcript ++ [entry]}
  end

  defp apply_update(r, %{"sessionUpdate" => "tool_call_update", "toolCallId" => tid} = u) do
    transcript =
      Enum.map(r.transcript, fn
        %{role: :tool, id: ^tid} = e ->
          %{e | status: u["status"] || e.status, text: u["title"] || e.text}

        e ->
          e
      end)

    %{r | transcript: transcript}
  end

  # Claude Code reports the outcome of a compaction in a status update.
  defp apply_update(r, %{"sessionUpdate" => "session_info_update"} = u) do
    case get_in(u, ["_meta", "ex_mcp", "claude_sdk"]) do
      %{"compactError" => error} when is_binary(error) ->
        append_message(r, "Compaction failed: #{error}")

      %{"compactResult" => result} when not is_nil(result) ->
        append_message(r, "Compacted the conversation.")

      _ ->
        r
    end
  end

  defp apply_update(r, _update), do: r

  # Streamed text joins the last agent message, unless a tool ran since.
  defp append_message(r, text) do
    case List.last(r.transcript) do
      %{role: :agent} = last ->
        %{r | transcript: List.replace_at(r.transcript, -1, %{last | text: last.text <> text})}

      _ ->
        %{
          r
          | transcript:
              r.transcript ++ [%{role: :agent, id: nil, text: text, status: "message", at: now()}]
        }
    end
  end

  # A compaction that ended without a word from the agent still says so.
  defp finish(%Request{kind: :compact, transcript: []} = r, "done", reason),
    do: finish(append_message(r, "Compacted the conversation."), "done", reason)

  defp finish(r, status, reason),
    do: %{r | status: status, stop_reason: reason, permission: nil}

  # What an annotation's thread gets when its request ends.
  defp final_reply(r) do
    text =
      r.transcript
      |> Enum.filter(&(&1.role == :agent))
      |> List.last()
      |> case do
        nil -> r.stop_reason || r.status
        %{text: text} -> String.trim(text)
      end

    %{text: text, status: if(r.status == "done", do: "done", else: "working"), at: now()}
  end

  # Permissions ---------------------------------------------------------------

  defp deny_pending(s, id) do
    case Map.pop(s.permissions, id) do
      {{from, _}, permissions} ->
        GenServer.reply(from, {:ok, %{"outcome" => "cancelled"}})
        %{s | permissions: permissions} |> update(id, &%{&1 | permission: nil})

      {nil, _} ->
        s
    end
  end

  defp tool_title(%{"title" => title}) when is_binary(title), do: title
  defp tool_title(%{"kind" => kind}) when is_binary(kind), do: kind
  defp tool_title(_), do: "a tool"

  # Helpers -------------------------------------------------------------------

  defp request(kind, text, opts) do
    %Request{
      id: 6 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false),
      kind: kind,
      session: session_key(opts),
      component: opts[:component],
      file: opts[:file],
      annotation_id: opts[:annotation_id],
      text: text,
      at: DateTime.utc_now(),
      meta: meta(Keyword.get(opts, :meta, %{}))
    }
  end

  # Request attributes: identifier keys, string values, no nils.
  defp meta(map) do
    for {k, v} <- map,
        Regex.match?(~r/\A[A-Za-z0-9_]+\z/, to_string(k)),
        not is_nil(v),
        into: %{},
        do: {k, if(is_binary(v), do: v, else: to_string(v))}
  end

  defp request!(s, id), do: Enum.find(s.requests, &(&1.id == id))

  defp update(s, id, fun) do
    %{s | requests: Enum.map(s.requests, fn r -> if r.id == id, do: fun.(r), else: r end)}
  end

  defp describe(reason) when is_binary(reason), do: reason
  defp describe(%{"message" => message}) when is_binary(message), do: message
  defp describe(%{message: message}) when is_binary(message), do: message
  defp describe(reason), do: inspect(reason)

  defp now, do: DateTime.utc_now()

  defp compact?(s),
    do: "compact" in s.commands or s.config[:adapter] in @compacting_adapters

  defp publish(s) do
    sessions =
      Map.new(s.sessions, fn {key, x} ->
        {key,
         %{
           status: x.status,
           conversation?: is_binary(x.id),
           usage: x.usage,
           cost: x.cost,
           mcp: x.mcp,
           studio_tools: x.studio_tools,
           notice: x.notice,
           busy?: busy?(s, key)
         }}
      end)

    public = %{
      configured?: configured?(s.config),
      name: name(s.config),
      status: s.status,
      error: s.error,
      queued: length(s.queue),
      compact?: compact?(s),
      mcp: Pyro.Studio.MCP.Stats.get(),
      requests: s.requests,
      sessions: sessions
    }

    :ets.insert(@table, {:state, public})
    Phoenix.PubSub.broadcast(Pyro.Studio.PubSub, @topic, {:agent, public})
    s
  end

  defp empty_state,
    do: %{
      configured?: false,
      name: nil,
      status: :off,
      error: nil,
      queued: 0,
      compact?: false,
      mcp: nil,
      requests: [],
      sessions: %{}
    }

  defp name(config) do
    cond do
      config[:name] -> config[:name]
      config[:adapter] -> config[:adapter] |> Module.split() |> List.last()
      config[:command] -> config[:command] |> List.first() |> Path.basename()
      true -> nil
    end
  end
end
