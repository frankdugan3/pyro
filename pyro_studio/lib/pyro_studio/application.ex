defmodule Pyro.Studio.Application do
  @moduledoc false

  use Application

  alias Pyro.Studio.Highlight
  alias Pyro.Studio.Plans
  alias Pyro.Studio.Web.Endpoint

  @impl true
  def start(_type, _args) do
    env = &Application.get_env(:pyro_studio, &1)
    stdio? = env.(:mcp_stdio) == true

    # The code tabs highlight with Lumis; compile its parsers off the first request.
    if not stdio?, do: Highlight.warm()

    children =
      [
        {Phoenix.PubSub, name: Pyro.Studio.PubSub},
        {Task.Supervisor, name: Pyro.Studio.TaskSupervisor},
        {Pyro.Studio.Generator, run_on_start: env.(:run_generator_on_start) == true},
        Pyro.Studio.Capture,
        Pyro.Studio.MCP.Stats,
        # The MCP server at /mcp; the router mounts it with Arbor.MCP.HttpPlug.
        not stdio? && env.(:mcp_http) == true &&
          {Arbor.MCP.Server.Runtime,
           id: :mcp,
           name: Pyro.Studio.MCP.Runtime,
           handler: Pyro.Studio.MCP.Server,
           transport: :mounted_http,
           request_timeout_ms: 300_000},
        not stdio? && Endpoint,
        # The Studio server owns the annotation files and the agent; the stdio
        # server does not. They start after the endpoint, so the agent (which
        # annotations can start, to deliver one left undelivered) never runs
        # before it can reach /mcp; the agent also waits for /mcp itself.
        not stdio? && Pyro.Studio.Agent,
        not stdio? && Pyro.Studio.Annotations
      ]
      |> Kernel.++(watchers(env.(:watch) == true, stdio?))
      |> Enum.filter(& &1)

    Supervisor.start_link(children, strategy: :one_for_one, name: Pyro.Studio.Supervisor)
  end

  # The library watcher runs the generator; the plans watcher lets an open
  # plan in the reader re-render. The stdio server serves no pages.
  defp watchers(false, _stdio?), do: []
  defp watchers(true, true), do: [Pyro.Studio.Watcher]
  defp watchers(true, false), do: [Pyro.Studio.Watcher, plans_watcher()]

  defp plans_watcher do
    Supervisor.child_spec(
      {Pyro.Studio.Watcher,
       name: Pyro.Studio.PlansWatcher,
       dir: Plans.dir(),
       debounce: 100,
       on_change: &Plans.broadcast/0},
      id: Pyro.Studio.PlansWatcher
    )
  end

  @impl true
  def config_change(changed, _new, removed) do
    Endpoint.config_change(changed, removed)
    :ok
  end
end
