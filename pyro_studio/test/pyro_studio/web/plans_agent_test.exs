defmodule Pyro.Studio.Web.PlansAgentTest do
  # The agent controls of the plans reader, against a fake ACP agent.
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.FakeACPAgent
  alias Pyro.Studio.Fixtures

  @moduletag :tmp_dir

  @plan """
  # Work

  ## First part

  Do the first thing.

  ```question
  **Which?** (a) or (b)?
  --- answer
  (a).
  ```

  ## Second part

  Do the second thing.
  """

  setup %{tmp_dir: tmp} do
    previous = Application.fetch_env!(:pyro_studio, :plans_path)
    File.cp_r!(Path.join(Fixtures.fixtures_path(), "plans"), tmp)
    File.write!(Path.join(tmp, "work.md"), @plan)
    Application.put_env(:pyro_studio, :plans_path, tmp)

    on_exit(fn ->
      Application.put_env(:pyro_studio, :plans_path, previous)
      FakeACPAgent.unconfigure()
    end)

    :ok
  end

  defp eventually(fun, tries \\ 200) do
    cond do
      fun.() ->
        :ok

      tries == 0 ->
        flunk(
          "the view did not update: #{inspect(Pyro.Studio.Agent.state().requests |> Enum.map(&{&1.status, &1.file, &1.transcript |> Enum.map(fn e -> e.text end)}))}"
        )

      true ->
        Process.sleep(10) && eventually(fun, tries - 1)
    end
  end

  test "the panel lists the actions; Process answers needs an answer", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/plans/work.md")

    assert has_element?(view, "#plan-process-answers:not([disabled])", "Process answers (1)")
    assert has_element?(view, ~s(#plan-agent select option[value="First part"]))
    assert has_element?(view, ~s(#plan-agent select option[value="Second part"]))
    assert has_element?(view, "#plan-agent-off", "No agent is configured")

    {:ok, view, _html} = live(conn, "/plans/roadmap.md")
    assert has_element?(view, "#plan-process-answers[disabled]")

    view |> element("#plan-agent-toggle") |> render_click()
    refute has_element?(view, "#plan-agent")
  end

  test "Process answers and Implement send the plan to the agent, and its output shows",
       %{conn: conn} do
    FakeACPAgent.configure()
    {:ok, view, _html} = live(conn, "/plans/work.md")

    view |> element("#plan-process-answers") |> render_click()
    assert_receive {:fake_agent_prompt, prompt}, 5_000
    assert prompt =~ ~s(kind="process_answers")
    assert prompt =~ ~s(file="plans/work.md")
    assert prompt =~ "Process the answered questions in plans/work.md."

    eventually(fn -> has_element?(view, "#plan-agent .agent-request.done", "Done.") end)

    # A finished request shows its answer; its steps open on demand.
    refute has_element?(view, "#plan-agent .agent-tool", "Read button.ex")
    view |> element("#plan-agent .agent-steps-toggle", "Show 2 steps") |> render_click()
    assert has_element?(view, "#plan-agent .agent-tool.completed", "Read button.ex")

    assert has_element?(
             view,
             "#plan-agent .agent-steps-toggle[aria-expanded=true]",
             "Hide 2 steps"
           )

    view
    |> form("#plan-agent form.plan-implement-form",
      section: "Second part",
      instructions: "Keep it small."
    )
    |> render_submit()

    assert_receive {:fake_agent_prompt, prompt}, 5_000
    assert prompt =~ ~s(kind="implement")
    assert prompt =~ ~s(Implement the open work of the section "Second part" of plans/work.md.)
    assert prompt =~ "Keep it small."
  end

  test "the plan has its own conversation, with its context, Compact and Clear",
       %{conn: conn} do
    FakeACPAgent.configure()
    {:ok, view, _html} = live(conn, "/plans/work.md")
    refute has_element?(view, "#plan-agent-compact")

    view |> form("#plan-agent form:not(.plan-implement-form)", text: "Hi.") |> render_submit()
    assert_receive {:fake_agent_prompt, _, sid}, 5_000
    eventually(fn -> has_element?(view, "#plan-agent .agent-request.done", "Done.") end)
    assert has_element?(view, "#plan-agent-context", "Context: 50k of 200k")
    assert has_element?(view, "#plan-agent-context .agent-context-percent", "25%")
    assert has_element?(view, ~s(#plan-agent-context [role=meter][aria-valuenow="25"]))
    assert has_element?(view, "#plan-agent-context", "$0.13 this conversation")
    assert has_element?(view, "#plan-agent-mcp", "MCP: pyro-studio (2 tools)")
    assert has_element?(view, "#plan-agent .agent-usage", "1.2k tokens · $0.13")
    refute has_element?(view, "#plan-agent-mcp-warning")
    assert has_element?(view, "#plan-agent-mcp-stats", "Studio MCP: running")

    view |> element("#plan-agent-reconnect") |> render_click()
    assert_receive {:fake_agent_session, :resumed, ^sid}, 5_000
    eventually(fn -> has_element?(view, "#plan-agent-notice", "Reconnected.") end)
    refute has_element?(view, "#plan-agent-mcp")

    # Another plan's panel shows none of it.
    {:ok, other, _html} = live(conn, "/plans/roadmap.md")
    refute has_element?(other, "#plan-agent .agent-request")
    refute has_element?(other, "#plan-agent-clear")

    view |> element("#plan-agent-compact") |> render_click()
    assert_receive {:fake_agent_prompt, "/compact", ^sid}, 5_000

    eventually(fn ->
      has_element?(view, "#plan-agent .agent-request.done", "Compacted the conversation.")
    end)

    assert has_element?(view, "#plan-agent-context", "Context: 2k of 200k")

    view |> element("#plan-agent-clear") |> render_click()
    assert_receive {:fake_agent_session, :closed, ^sid}, 5_000
    eventually(fn -> not has_element?(view, "#plan-agent .agent-request") end)
    refute has_element?(view, "#plan-agent-context")
  end

  test "the panel warns when the agent has no pyro-studio MCP server", %{conn: conn} do
    FakeACPAgent.configure(mcp_servers: [%{"name" => "github", "status" => "connected"}])
    {:ok, view, _html} = live(conn, "/plans/work.md")

    view |> form("#plan-agent form:not(.plan-implement-form)", text: "Hi.") |> render_submit()

    eventually(fn ->
      has_element?(
        view,
        "#plan-agent-mcp-warning",
        "The agent has no pyro-studio MCP server, so it cannot use Studio's tools (it has: github)."
      )
    end)

    refute has_element?(view, "#plan-agent-mcp")
  end

  test "a permission request shows its choices, and the choice goes to the agent", %{conn: conn} do
    FakeACPAgent.configure()
    {:ok, view, _html} = live(conn, "/plans/work.md")

    view
    |> form("#plan-agent form:not(.plan-implement-form)", text: "Change it [permission].")
    |> render_submit()

    eventually(fn -> has_element?(view, "#plan-agent .agent-permission button", "Allow") end)
    view |> element("#plan-agent .agent-permission button", "Allow") |> render_click()

    eventually(fn ->
      has_element?(view, "#plan-agent .agent-request.done", "Permission: allow.")
    end)
  end
end
