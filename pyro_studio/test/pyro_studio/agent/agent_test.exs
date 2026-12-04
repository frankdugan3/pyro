defmodule Pyro.Studio.AgentTest do
  # The Agent server is a singleton of the application.
  use ExUnit.Case, async: false

  alias Pyro.Studio.Agent
  alias Pyro.Studio.FakeACPAgent

  setup do
    fake = FakeACPAgent.start()
    Agent.subscribe()

    on_exit(fn ->
      Application.put_env(:pyro_studio, :agent, [])
      Agent.reset()
    end)

    %{fake: fake}
  end

  defp configure(fake, opts \\ []) do
    Application.put_env(:pyro_studio, :agent, FakeACPAgent.config(fake, opts))
  end

  defp await(fun, timeout \\ 5_000) do
    receive do
      {:agent, state} -> if fun.(state), do: state, else: await(fun, timeout)
    after
      timeout -> flunk("the agent state did not change: #{inspect(Agent.state(), pretty: true)}")
    end
  end

  defp request(state, id), do: Enum.find(state.requests, &(&1.id == id))

  @tag :tmp_dir
  test "Claude Code's MCP config file is written in the session directory", %{tmp_dir: tmp} do
    path = Agent.write_mcp_config(cwd: tmp)
    assert path == Path.join([tmp, ".pyro-studio", "mcp.json"])

    assert %{"mcpServers" => %{"pyro-studio" => %{"type" => "http", "url" => url}}} =
             path |> File.read!() |> Jason.decode!()

    assert String.ends_with?(url, "/mcp")
    assert File.read!(Path.join([tmp, ".pyro-studio", ".gitignore"])) == "*\n"

    custom = Path.join(tmp, "elsewhere/mcp.json")
    assert Agent.write_mcp_config(cwd: tmp, mcp_config_path: custom) == custom
    assert File.exists?(custom)
  end

  test "without configuration there is no agent" do
    Application.put_env(:pyro_studio, :agent, [])
    assert {:error, :not_configured} = Agent.ask(:ask, "Hello?")
    refute Agent.state().configured?
  end

  test "a request becomes a prompt, and the agent's messages and tools its transcript", %{
    fake: fake
  } do
    configure(fake)

    {:ok, id} =
      Agent.ask(:review, "Review it.",
        component: "Pyro.Components.Button",
        meta: %{story: "default"}
      )

    assert_receive {:fake_agent_prompt, prompt}, 5_000
    assert prompt =~ "You are working for a developer in Pyro Studio"

    assert prompt =~
             ~s(<studio-request kind="review" request_id="#{id}" component="Pyro.Components.Button" story="default">)

    assert prompt =~ "Review it."

    state = await(&(request(&1, id).status == "done"))
    assert state.status == :ready
    assert state.name == "Fake"

    assert [
             %{role: :agent, text: "Looking at it."},
             %{role: :tool, text: "Read button.ex", status: "completed"},
             %{role: :agent, text: "Done."}
           ] = request(state, id).transcript

    # The next prompt of the session has no introduction.
    {:ok, _} = Agent.ask(:ask, "And now?", component: "Pyro.Components.Button")
    assert_receive {:fake_agent_prompt, prompt}, 5_000
    refute prompt =~ "You are working for"
  end

  test "a permission request waits for the developer's choice", %{fake: fake} do
    configure(fake)
    {:ok, id} = Agent.ask(:fix, "Fix it [permission].")

    state = await(&(request(&1, id).permission != nil))

    assert %{tool: "Edit button.ex", options: [%{id: "allow"}, %{id: "reject"}]} =
             request(state, id).permission

    :ok = Agent.permit(id, "reject")
    state = await(&(request(&1, id).status == "done"))
    assert List.last(request(state, id).transcript).text == "Permission: reject."
  end

  test "permissions: :allow answers for the developer", %{fake: fake} do
    configure(fake, permissions: :allow)
    {:ok, id} = Agent.ask(:fix, "Fix it [permission].")
    state = await(&(request(&1, id).status == "done"))
    assert List.last(request(state, id).transcript).text == "Permission: allow."
  end

  test "cancel stops a running prompt and drops a queued one", %{fake: fake} do
    configure(fake)
    {:ok, running} = Agent.ask(:ask, "[hang]")
    {:ok, queued} = Agent.ask(:ask, "Later.")
    await(&(request(&1, running).status == "working"))

    :ok = Agent.cancel(queued)
    :ok = Agent.cancel(running)

    state = await(&(request(&1, running).status == "cancelled"))
    assert request(state, queued).status == "cancelled"
  end

  test "a request records its usage; the session its MCP servers, tools and cost",
       %{fake: fake} do
    configure(fake)
    {:ok, a} = Agent.ask(:ask, "Hi.", file: "plans/dsl.md")
    state = await(&(request(&1, a).status == "done"))

    assert request(state, a).usage == %{tokens: 1_234, cost: 0.125}

    assert %{
             mcp: [%{name: "pyro-studio", status: "connected"}],
             studio_tools: 2,
             cost: 0.125,
             usage: %{used: 50_000, size: 200_000}
           } = state.sessions["plan:dsl.md"]

    {:ok, b} = Agent.ask(:ask, "Again.", file: "plans/dsl.md")
    state = await(&(request(&1, b).status == "done"))
    assert state.sessions["plan:dsl.md"].cost == 0.25
  end

  describe "sessions" do
    test "each plan and component has its own session, introduced once", %{fake: fake} do
      configure(fake)

      {:ok, a} = Agent.ask(:implement, "Do it.", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, first, plan_sid}, 5_000
      assert first =~ "This conversation is about one plan (plans/dsl.md)"
      await(&(request(&1, a).status == "done"))

      {:ok, b} = Agent.ask(:ask, "Hm?", component: "Pyro.Components.Button")
      assert_receive {:fake_agent_prompt, second, button_sid}, 5_000
      assert second =~ "You are working for"
      assert button_sid != plan_sid
      await(&(request(&1, b).status == "done"))

      {:ok, _} = Agent.ask(:ask, "More?", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, third, ^plan_sid}, 5_000
      refute third =~ "You are working for"

      assert request(Agent.state(), a).session == "plan:dsl.md"
      assert request(Agent.state(), b).session == "component:Pyro.Components.Button"
    end

    test "compact sends the agent's command in the session and shows the new usage",
         %{fake: fake} do
      configure(fake)
      assert {:error, :no_session} = Agent.compact("plan:dsl.md")

      {:ok, a} = Agent.ask(:ask, "Hi.", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, _, sid}, 5_000
      state = await(&(request(&1, a).status == "done"))
      assert state.compact?
      assert state.sessions["plan:dsl.md"].usage == %{used: 50_000, size: 200_000}

      {:ok, c} = Agent.compact("plan:dsl.md")
      assert_receive {:fake_agent_prompt, "/compact", ^sid}, 5_000
      state = await(&(request(&1, c).status == "done"))
      assert [%{text: "Compacted the conversation."}] = request(state, c).transcript
      assert state.sessions["plan:dsl.md"].usage == %{used: 2_000, size: 200_000}
    end

    test "clear ends the session; the next request starts a new one", %{fake: fake} do
      configure(fake)
      {:ok, a} = Agent.ask(:ask, "[hang]", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, _, sid}, 5_000
      await(&(request(&1, a).status == "working"))
      assert {:error, :busy} = Agent.clear_session("plan:dsl.md")

      :ok = Agent.cancel(a)
      await(&(request(&1, a).status == "cancelled"))
      :ok = Agent.clear_session("plan:dsl.md")
      assert_receive {:fake_agent_session, :closed, ^sid}, 5_000

      state = Agent.state()
      refute Map.has_key?(state.sessions, "plan:dsl.md")
      refute Enum.any?(state.requests, &(&1.session == "plan:dsl.md"))

      {:ok, _} = Agent.ask(:ask, "Again.", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, prompt, new_sid}, 5_000
      assert new_sid != sid
      assert prompt =~ "You are working for"
    end

    @tag :tmp_dir
    test "saved sessions resume after a restart of Studio", %{fake: fake, tmp_dir: tmp} do
      path = Path.join(tmp, "sessions.json")
      configure(fake, sessions_path: path)

      {:ok, a} = Agent.ask(:ask, "Hi.", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, _, sid}, 5_000
      await(&(request(&1, a).status == "done"))

      assert %{"Fake" => %{"plan:dsl.md" => %{"id" => ^sid, "greeted" => true}}} =
               path |> File.read!() |> Jason.decode!()

      # Forget everything in memory, as a new Studio would, with a new agent.
      Agent.reset()
      configure(FakeACPAgent.start(), sessions_path: path)

      {:ok, _} = Agent.ask(:ask, "Still there?", file: "plans/dsl.md")
      assert_receive {:fake_agent_session, :resumed, ^sid}, 5_000
      assert_receive {:fake_agent_prompt, prompt, ^sid}, 5_000
      refute prompt =~ "You are working for"
    end

    test "reconnect restarts the session's process and keeps the conversation", %{fake: fake} do
      configure(fake)
      assert {:error, :no_session} = Agent.reconnect("plan:dsl.md")

      {:ok, a} = Agent.ask(:ask, "Hi.", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, _, sid}, 5_000
      await(&(request(&1, a).status == "done"))

      :ok = Agent.reconnect("plan:dsl.md")
      assert_receive {:fake_agent_session, :closed, ^sid}, 5_000
      assert_receive {:fake_agent_session, :resumed, ^sid}, 5_000

      state = await(&(&1.sessions["plan:dsl.md"].status == :open))
      assert state.sessions["plan:dsl.md"].mcp == nil
      assert state.sessions["plan:dsl.md"].notice =~ "Reconnected"

      # The next request reports the servers again and is not introduced twice.
      {:ok, b} = Agent.ask(:ask, "Still there?", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, prompt, ^sid}, 5_000
      refute prompt =~ "You are working for"
      state = await(&(request(&1, b).status == "done"))
      assert [%{name: "pyro-studio"}] = state.sessions["plan:dsl.md"].mcp
      assert state.sessions["plan:dsl.md"].notice == nil
    end

    test "an idle session is closed in the agent and resumes on its next request",
         %{fake: fake} do
      configure(fake, idle_timeout: 50)

      {:ok, a} = Agent.ask(:ask, "Hi.", file: "plans/dsl.md")
      assert_receive {:fake_agent_prompt, _, sid}, 5_000
      await(&(request(&1, a).status == "done"))

      assert_receive {:fake_agent_session, :closed, ^sid}, 5_000
      await(&(&1.sessions["plan:dsl.md"].status == :idle))

      {:ok, _} = Agent.ask(:ask, "Back.", file: "plans/dsl.md")
      assert_receive {:fake_agent_session, :resumed, ^sid}, 5_000
      assert_receive {:fake_agent_prompt, _, ^sid}, 5_000
    end
  end
end
