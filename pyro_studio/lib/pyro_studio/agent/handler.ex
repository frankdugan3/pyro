defmodule Pyro.Studio.Agent.Handler do
  @moduledoc """
  The `Arbor.ACP.Client.Handler` of Studio's agent connection. It forwards
  the agent's session updates to `Pyro.Studio.Agent`, and asks it to decide
  each permission request: the decision waits for the developer in Studio,
  so it runs as async work and does not hold up the client.
  """

  @behaviour Arbor.ACP.Client.Handler

  alias Pyro.Studio.Agent

  @impl true
  def init(opts), do: {:ok, %{agent: Keyword.fetch!(opts, :agent)}}

  @impl true
  def handle_session_update(session_id, update, state) do
    send(state.agent, {:agent_update, session_id, update})
    {:ok, state}
  end

  @impl true
  def handle_permission_request(session_id, tool_call, options, state) do
    {:async, fn -> Agent.permission(session_id, tool_call, options) end, state}
  end
end
