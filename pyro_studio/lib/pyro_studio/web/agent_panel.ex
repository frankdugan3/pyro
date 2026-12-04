defmodule Pyro.Studio.Web.AgentPanel do
  @moduledoc """
  The agent panel of the component and plan pages: one session of the agent
  (the page's own conversation, see `Pyro.Studio.Agent`), its requests with
  what the agent says and the tools it runs, how full its context is, and
  the controls: *Cancel*, the agent's permission choices, *Compact* and
  *Clear* (the session), *Stop* and *Restart* (the agent).

  The page passes the agent state (`Pyro.Studio.Agent.state/0`, kept fresh
  from `{:agent, state}`), the session key and, in the default slot, its own
  actions (they send their events to the page):

      <.live_component module={AgentPanel} id="agent-panel" agent={@agent}
        session="plan:x.md">
        <button phx-click="plan_process_answers">Process answers</button>
      </.live_component>

  The panel handles its own controls.
  """

  use Pyro.Studio.Web, :live_component

  alias Pyro.Studio.Agent
  alias Pyro.Studio.Annotations

  @impl true
  def update(assigns, socket) do
    socket =
      socket
      |> assign(assigns)
      |> assign_new(:class, fn -> nil end)
      |> assign_new(:expanded, fn -> MapSet.new() end)

    %{agent: agent, session: key} = socket.assigns

    {:ok,
     assign(socket,
       requests: Enum.filter(agent.requests, &(&1.session == key)),
       conversation: Map.get(agent[:sessions] || %{}, key)
     )}
  end

  # A finished request shows its answer; its steps open on demand.
  def handle_event("toggle", %{"id" => id}, socket) do
    expanded = socket.assigns.expanded

    expanded =
      if MapSet.member?(expanded, id),
        do: MapSet.delete(expanded, id),
        else: MapSet.put(expanded, id)

    {:noreply, assign(socket, expanded: expanded)}
  end

  @impl true
  def handle_event("cancel", %{"id" => id}, socket) do
    request = Enum.find(socket.assigns.requests, &(&1.id == id))

    # An annotation request is withdrawn by dismissing the annotation.
    if request && request.annotation_id,
      do: Annotations.dismiss(request.annotation_id, "cancelled in Studio")

    Agent.cancel(id)
    {:noreply, socket}
  end

  def handle_event("permit", %{"id" => id, "option" => option}, socket) do
    Agent.permit(id, option)
    {:noreply, socket}
  end

  def handle_event("start", _params, socket) do
    if socket.assigns.agent.status == :off, do: Agent.start(), else: Agent.restart()
    {:noreply, socket}
  end

  def handle_event("stop", _params, socket) do
    Agent.stop()
    {:noreply, socket}
  end

  def handle_event("reconnect", _params, socket) do
    Agent.reconnect(socket.assigns.session)
    {:noreply, socket}
  end

  def handle_event("compact", _params, socket) do
    Agent.compact(socket.assigns.session)
    {:noreply, socket}
  end

  def handle_event("clear", _params, socket) do
    Agent.clear_session(socket.assigns.session)
    {:noreply, assign(socket, expanded: MapSet.new())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <section class={["agent", @class]} id={@id}>
      <h3 class="panel-head">
        Agent
        <span class="agent-head-tools">
          <button
            :if={
              @agent.compact? && @conversation && @conversation.conversation? &&
                !@conversation.busy?
            }
            type="button"
            class="link"
            id={"#{@id}-compact"}
            phx-click="compact"
            phx-target={@myself}
            title="Summarize this conversation to free the agent's context"
          >
            Compact
          </button>
          <button
            :if={(@conversation != nil or @requests != []) and not busy?(@conversation, @requests)}
            type="button"
            class="link"
            id={"#{@id}-clear"}
            phx-click="clear"
            phx-target={@myself}
            title="End this conversation: the agent forgets it, and the next request starts a new one"
            data-confirm="Clear this conversation? The agent forgets it and its requests are removed."
          >
            Clear
          </button>
          <button
            :if={@agent.status in [:starting, :ready]}
            type="button"
            class="link"
            id={"#{@id}-stop"}
            phx-click="stop"
            phx-target={@myself}
            data-confirm="Stop the agent? A running request fails."
          >
            Stop
          </button>
          <button
            :if={@agent.configured? and @agent.status in [:ready, :failed]}
            type="button"
            class="link"
            id={"#{@id}-restart"}
            phx-click="start"
            phx-target={@myself}
          >
            Restart
          </button>
        </span>
      </h3>
      <p :if={not @agent.configured?} class="agent-off" id={"#{@id}-off"}>
        No agent is configured. Set <code>config :pyro_studio, :agent</code>
        in <code>pyro_studio/config/local.exs</code>
        (see <code>Pyro.Studio.Agent</code>).
      </p>
      <p
        :if={@agent.configured? and @agent.status == :failed}
        class="agent-off"
        id={"#{@id}-failed"}
      >
        The agent stopped: {@agent.error}
      </p>
      <div
        :if={@conversation && @conversation.conversation?}
        class="agent-context"
        id={"#{@id}-context"}
      >
        <% {label, percent} = context(@conversation.usage) %>
        <p class="agent-context-line">
          <span>{label}</span>
          <span :if={percent} class="agent-context-percent">{percent}%</span>
        </p>
        <div
          :if={percent}
          class={["agent-context-bar", percent >= 80 && "full"]}
          role="meter"
          aria-label="Context used"
          aria-valuemin="0"
          aria-valuemax="100"
          aria-valuenow={percent}
        >
          <span style={"width: #{min(percent, 100)}%"}></span>
        </div>
        <p class="agent-context-line">
          <span :if={@conversation.cost}>{money(@conversation.cost)} this conversation</span>
          <span :if={mcp_ok?(@conversation)} class="agent-mcp" id={"#{@id}-mcp"}>
            MCP: pyro-studio ({@conversation.studio_tools} tools)
          </span>
          <span :if={@conversation.status == :idle}>paused; resumes with the next request</span>
        </p>
      </div>
      <p
        :if={@conversation && @conversation.mcp && not mcp_ok?(@conversation)}
        class="agent-mcp-warning"
        id={"#{@id}-mcp-warning"}
      >
        {mcp_warning(@conversation)}
      </p>
      <p :if={@agent.configured? and @agent.mcp} class="agent-mcp-stats" id={"#{@id}-mcp-stats"}>
        <span>{mcp_stats(@agent.mcp)}</span>
        <button
          :if={
            @conversation && @conversation.conversation? && !@conversation.busy? &&
              @conversation.status in [:open, :idle]
          }
          type="button"
          class="link"
          id={"#{@id}-reconnect"}
          phx-click="reconnect"
          phx-target={@myself}
          title="Restart this conversation's agent process (the conversation is kept), so it connects to Studio's MCP server again"
        >
          Reconnect MCP
        </button>
      </p>
      <p :if={@conversation && @conversation.notice} class="agent-notice" id={"#{@id}-notice"}>
        {@conversation.notice}
      </p>
      {render_slot(@inner_block)}
      <ol class="agent-log" id={"#{@id}-log"}>
        <li
          :for={req <- @requests}
          class={["agent-request", req.status]}
          id={"agent-request-#{req.id}"}
        >
          <p class="agent-meta">
            <span class="agent-kind">{kind(req.kind)}</span>
            <span class="agent-req-status">{req.status}</span>
            <span>{Calendar.strftime(req.at, "%H:%M")}</span>
            <span :if={req.usage} class="agent-usage">{request_usage(req.usage)}</span>
            <button
              :if={req.status in ~w(queued working)}
              type="button"
              class="link"
              phx-click="cancel"
              phx-value-id={req.id}
              phx-target={@myself}
            >
              Cancel
            </button>
          </p>
          <p :if={req.text} class="agent-text">{summary(req)}</p>
          <% {steps, answer} = split(req)
          open? = MapSet.member?(@expanded, req.id) %>
          <button
            :if={steps != [] and answer != nil}
            type="button"
            class="link agent-steps-toggle"
            aria-expanded={to_string(open?)}
            phx-click="toggle"
            phx-value-id={req.id}
            phx-target={@myself}
          >
            {if open?, do: "Hide", else: "Show"} {length(steps)} {if length(steps) == 1,
              do: "step",
              else: "steps"}
          </button>
          <div :if={answer == nil or open?} class="agent-steps">
            <.entry :for={entry <- steps} entry={entry} />
          </div>
          <.entry :if={answer} entry={answer} />
          <div :if={req.permission} class="agent-permission" id={"agent-permission-#{req.id}"}>
            <p>The agent asks to run {req.permission.tool}.</p>
            <button
              :for={option <- req.permission.options}
              type="button"
              class={option.kind}
              phx-click="permit"
              phx-value-id={req.id}
              phx-value-option={option.id}
              phx-target={@myself}
            >
              {option.name}
            </button>
          </div>
          <p :if={req.status == "failed" and req.stop_reason} class="agent-error">
            {req.stop_reason}
          </p>
        </li>
      </ol>
    </section>
    """
  end

  attr :entry, :map, required: true

  defp entry(%{entry: %{role: :agent}} = assigns) do
    ~H"""
    <div class="agent-reply">{Pyro.Studio.Markdown.html(@entry.text)}</div>
    """
  end

  defp entry(assigns) do
    ~H"""
    <p class={["agent-tool", @entry.status]}>{@entry.text}</p>
    """
  end

  # A finished request's last message is its answer; everything before it
  # is steps. A running request is all steps.
  defp split(%{status: status, transcript: transcript})
       when status in ~w(done cancelled failed) do
    case List.last(transcript) do
      %{role: :agent} = answer -> {Enum.drop(transcript, -1), answer}
      _ -> {transcript, nil}
    end
  end

  defp split(%{transcript: transcript}), do: {transcript, nil}

  defp kind(kind), do: kind |> to_string() |> String.replace("_", " ")

  # The session can be cleared when nothing of it is queued or running.
  defp busy?(conversation, requests),
    do:
      (conversation != nil and conversation.busy?) or
        Enum.any?(requests, &(&1.status in ~w(queued working cancelling)))

  # `{label, percent | nil}` of the context.
  defp context(%{used: used, size: size}) when is_integer(used) and is_integer(size) and size > 0,
    do: {"Context: #{tokens(used)} of #{tokens(size)}", round(used * 100 / size)}

  defp context(%{used: used}) when is_integer(used), do: {"Context: #{tokens(used)}", nil}
  defp context(_usage), do: {"Context: not reported yet", nil}

  defp request_usage(%{tokens: tokens, cost: cost}) do
    [tokens && "#{tokens(tokens)} tokens", cost && money(cost)]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp tokens(n) when n >= 1_000_000, do: "#{trim(Float.round(n / 1_000_000, 2))}M"
  defp tokens(n) when n >= 1000, do: "#{trim(Float.round(n / 1000, 1))}k"
  defp tokens(n), do: to_string(n)

  defp trim(float), do: float |> to_string() |> String.replace_suffix(".0", "")

  defp money(usd) when usd < 0.01, do: "<$0.01"
  defp money(usd), do: "$" <> :erlang.float_to_binary(usd / 1, decimals: 2)

  # Studio's side: whether the server runs, who connected, what it served.
  defp mcp_stats(%{up?: false}), do: "Studio MCP: not running"

  defp mcp_stats(stats) do
    calls =
      case stats do
        %{calls: 0} -> "no tool calls yet"
        %{calls: n, failed: 0} -> "#{n} tool #{if n == 1, do: "call", else: "calls"}"
        %{calls: n, failed: f} -> "#{n} tool calls, #{f} failed"
      end

    last =
      case stats.last do
        %{tool: tool, ok?: ok?, at: at} ->
          " · last: #{tool}#{if ok?, do: "", else: " (failed)"} at #{Calendar.strftime(at, "%H:%M:%S")}"

        nil ->
          ""
      end

    clients =
      case stats.clients do
        [] ->
          "no clients yet"

        [%{name: name, at: at} | _] ->
          "last client #{name} at #{Calendar.strftime(at, "%H:%M:%S")}"
      end

    "Studio MCP: running · #{clients} · #{calls}#{last}"
  end

  defp mcp_ok?(%{mcp: servers}) when is_list(servers),
    do: Enum.any?(servers, &(&1.name == "pyro-studio" and &1.status == "connected"))

  defp mcp_ok?(_conversation), do: false

  defp mcp_warning(%{mcp: servers}) do
    case Enum.find(servers, &(&1.name == "pyro-studio")) do
      nil ->
        names = Enum.map_join(servers, ", ", & &1.name)

        "The agent has no pyro-studio MCP server, so it cannot use Studio's tools " <>
          if(names == "", do: "(it reports no MCP servers).", else: "(it has: #{names}).")

      %{status: status} ->
        "The agent's pyro-studio MCP server is #{status}, so it cannot use Studio's tools."
    end
  end

  # The developer's own words for an ask; the first line otherwise.
  defp summary(%{kind: :ask, text: text}) do
    case String.split(text, ": ", parts: 2) do
      [_, question] -> question
      _ -> text
    end
  end

  defp summary(%{text: text}), do: text |> String.split("\n") |> hd()
end
