defmodule Pyro.Studio.FakeACPAgent do
  @moduledoc """
  A native ACP agent for the tests of `Pyro.Studio.Agent`, on the in-memory
  transport of `arbor_acp`. For each prompt it says something, runs a fake
  tool, asks for permission when the prompt has "[permission]", and ends the
  turn; a prompt with "[hang]" waits until it is cancelled. It lists a
  `compact` command, reports context usage, answers `/compact`, and resumes
  and closes sessions. It sends its owner `{:fake_agent_prompt, text}`,
  `{:fake_agent_prompt, text, session_id}` and
  `{:fake_agent_session, :new | :resumed | :closed, session_id}`.

  `start/1` starts it and returns the client options that connect to it.
  """

  @behaviour Arbor.ACP.Agent.Handler

  alias Arbor.ACP.Agent
  alias Arbor.ACP.Agent.Transport.Memory

  @doc """
  Starts the agent; returns `[agent: pid, client_opts: [...]]`. Options:
  `:owner` (default the caller) and `:mcp_servers`, the MCP servers it says
  it has when a session starts (default a connected `pyro-studio`).
  """
  def start(opts \\ []) do
    {:ok, pair} = Memory.new_pair()

    {:ok, agent} =
      Agent.start_link(
        handler: __MODULE__,
        handler_opts: [
          owner: Keyword.get(opts, :owner, self()),
          mcp_servers:
            Keyword.get(opts, :mcp_servers, [%{"name" => "pyro-studio", "status" => "connected"}])
        ],
        transport: {:memory, pair}
      )

    [agent: agent, client_opts: [transport_mod: Memory, peer: pair, role: :client]]
  end

  @doc """
  Starts the agent and makes it Studio's agent (`config :pyro_studio, :agent`).
  Call `unconfigure/0` in `on_exit`.
  """
  def configure(opts \\ []) do
    {fake_opts, opts} = Keyword.split(opts, [:mcp_servers])
    fake = start(fake_opts)
    Application.put_env(:pyro_studio, :agent, config(fake, opts))
    fake
  end

  @doc """
  Studio's agent config for a started fake. The sessions are not saved,
  unless `opts` gives a `:sessions_path`.
  """
  def config(fake, opts \\ []) do
    Keyword.merge(
      [
        command: ["fake-agent"],
        name: "Fake",
        client_opts: fake[:client_opts],
        sessions_path: false
      ],
      opts
    )
  end

  @doc "Removes Studio's agent and stops it."
  def unconfigure do
    Application.put_env(:pyro_studio, :agent, [])
    Pyro.Studio.Agent.reset()
  end

  @impl true
  def init(opts),
    do:
      {:ok,
       %{owner: Keyword.get(opts, :owner), mcp: Keyword.get(opts, :mcp_servers), prompts: %{}}}

  @impl true
  def handle_new_session(_params, _ctx, state) do
    id = "fake-session-#{System.unique_integer([:positive])}"
    notify(state, {:fake_agent_session, :new, id})
    {:reply, %{"sessionId" => id}, state}
  end

  # Any session this fake (or an earlier one) made can be resumed, as if the
  # agent kept its history on disk.
  @impl true
  def handle_resume_session(%{"sessionId" => "fake-session-" <> _ = id}, _ctx, state) do
    notify(state, {:fake_agent_session, :resumed, id})
    {:reply, %{}, state}
  end

  def handle_resume_session(_params, _ctx, state),
    do: {:error, %{"code" => -32_002, "message" => "no such session"}, state}

  @impl true
  def handle_close_session(id, _ctx, state) do
    notify(state, {:fake_agent_session, :closed, id})
    {:reply, %{}, state}
  end

  @impl true
  def handle_prompt(session_id, [%{"text" => "/compact"}], ctx, state) do
    notify(state, {:fake_agent_prompt, "/compact", session_id})
    agent = ctx.agent

    Task.start(fn ->
      Agent.usage(agent, session_id, 2_000, 200_000)
      Agent.finish_prompt(agent, ctx.prompt_id, "end_turn")
    end)

    {:noreply, state}
  end

  def handle_prompt(session_id, prompt, ctx, state) do
    text = Enum.map_join(prompt, "", &(&1["text"] || ""))
    notify(state, {:fake_agent_prompt, text})
    notify(state, {:fake_agent_prompt, text, session_id})
    agent = ctx.agent

    mcp = state.mcp

    Task.start(fn ->
      Agent.session_info(agent, session_id, %{
        "_meta" => %{
          "ex_mcp" => %{
            "claude_sdk" => %{
              "status" => "initialized",
              "mcpServers" => mcp,
              "tools" => ["Read", "mcp__pyro-studio__get_component", "mcp__pyro-studio__snapshot"]
            }
          }
        }
      })

      Agent.available_commands(agent, session_id, [
        %{"name" => "compact", "description" => "Compact the conversation"}
      ])

      Agent.usage(agent, session_id, 50_000, 200_000)
      Agent.agent_message(agent, session_id, "Looking ")
      Agent.agent_message(agent, session_id, "at it.")

      Agent.tool_call(agent, session_id, %{
        "toolCallId" => "t1",
        "title" => "Read button.ex",
        "kind" => "read",
        "status" => "in_progress"
      })

      outcome =
        if String.contains?(text, "[permission]") do
          options = [
            %{"optionId" => "allow", "name" => "Allow", "kind" => "allow_once"},
            %{"optionId" => "reject", "name" => "Reject", "kind" => "reject_once"}
          ]

          case Agent.request_permission(
                 agent,
                 session_id,
                 %{"toolCallId" => "t2", "title" => "Edit button.ex"},
                 options,
                 timeout: 30_000
               ) do
            {:ok, %{"outcome" => %{"optionId" => id}}} -> id
            {:ok, %{"optionId" => id}} -> id
            {:ok, other} -> inspect(other)
            error -> inspect(error)
          end
        end

      Agent.tool_call_update(agent, session_id, %{"toolCallId" => "t1", "status" => "completed"})

      unless String.contains?(text, "[hang]") do
        Agent.agent_message(
          agent,
          session_id,
          if(outcome, do: "Permission: #{outcome}.", else: "Done.")
        )

        Agent.finish_prompt(agent, ctx.prompt_id, %{
          "stopReason" => "end_turn",
          "usage" => %{"inputTokens" => 1_000, "outputTokens" => 234},
          "_meta" => %{"ex_mcp" => %{"claude_sdk" => %{"totalCostUsd" => 0.125}}}
        })
      end
    end)

    {:noreply, put_in(state.prompts[session_id], ctx.prompt_id)}
  end

  defp notify(%{owner: nil}, _message), do: :ok
  defp notify(%{owner: owner}, message), do: send(owner, message)

  @impl true
  def handle_cancel(session_id, ctx, state) do
    case state.prompts[session_id] do
      nil -> :ok
      id -> Task.start(fn -> Agent.finish_prompt(ctx.agent, id, "cancelled") end)
    end

    {:noreply, state}
  end
end
