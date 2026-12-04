defmodule Pyro.Studio.Web.PlansLive do
  @moduledoc """
  The plans reader at `/plans` and `/plans/<path>`: a list of the plans, the
  selected plan and its table of contents (`Pyro.Studio.Plans`).

  The plan renders block by block, so each block can be edited and deleted:

    * Click a block (or its **Edit** button) to edit its Markdown. **Save**
      (or Ctrl+Enter) writes it; **Cancel** (or Escape) drops the change. A
      block saved empty is deleted. One block is edited at a time.
    * **Delete** removes a block. **Delete plan** removes the file.
    * A question block (`Pyro.Studio.Plans.Question`) has an answer field
      with **Save answer** (or Alt+Enter) and **Cancel**.
    * The last change can be undone from the bar at the top.
    * Alt+N and Alt+P move to the next and previous question and focus its
      answer field. A newly selected plan opens at the top of the page.

  The page re-renders when a plan changes on disk, except while a block is
  being edited: then it reloads after Save or Cancel. A save finds its block
  by its text, so it never overwrites an edit made meanwhile.

  The agent panel (`Pyro.Studio.Web.AgentPanel`) beside the plan sends it to
  the agent (`Pyro.Studio.Agent`, prompts in `Pyro.Studio.Plans.Prompts`):
  **Process answers** works the answered questions into the plan,
  **Implement** does its open work (the whole plan or one `##` section,
  with optional instructions), and a free question. The panel shows what
  the agent says and does, with its permission requests and *Cancel*;
  *Agent* in the toolbar hides it. The agent's edits to the plan show as
  they land.
  """

  use Pyro.Studio.Web, :live_view

  alias Phoenix.LiveView.JS
  alias Pyro.Studio.Agent
  alias Pyro.Studio.Plans
  alias Pyro.Studio.Plans.Prompts
  alias Pyro.Studio.Web.AgentPanel
  alias Pyro.Studio.Web.UITheme

  on_mount UITheme

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Plans.subscribe()
      Agent.subscribe()
    end

    {:ok,
     assign(socket,
       plans: Plans.list(),
       path: nil,
       plan: nil,
       error: nil,
       editing: nil,
       stale: false,
       answer_revs: %{},
       undo: nil,
       notice: nil,
       agent: Agent.state(),
       agent_form: 0,
       show_agent: true
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    path =
      case params["path"] do
        [_ | _] = segments -> Path.join(segments)
        _ -> socket.assigns.plans |> List.first() |> then(&(&1 && &1.path))
      end

    changed? = path != socket.assigns.path

    socket =
      if changed?,
        do: assign(socket, path: path, editing: nil, notice: nil),
        else: assign(socket, path: path)

    {:noreply, load(socket)}
  end

  @impl true
  def handle_event("edit_block", %{"index" => index}, socket) do
    # One block at a time: a click elsewhere does not drop an open edit.
    if socket.assigns.editing,
      do: {:noreply, socket},
      else: {:noreply, assign(socket, editing: to_index(index), notice: nil)}
  end

  def handle_event("cancel_edit", _params, socket),
    do: {:noreply, socket |> assign(editing: nil) |> load()}

  def handle_event("save_block", %{"index" => index, "source" => source}, socket) do
    with_block(socket, index, fn block ->
      label = if String.trim(source) == "", do: "Deleted a block.", else: "Saved the block."
      change(socket, Plans.update_block(socket.assigns.path, block, source), label)
    end)
  end

  def handle_event("delete_block", %{"index" => index}, socket) do
    with_block(socket, index, fn block ->
      change(socket, Plans.update_block(socket.assigns.path, block, ""), "Deleted a block.")
    end)
  end

  def handle_event("save_answer", %{"index" => index, "answer" => answer}, socket) do
    with_block(socket, index, fn block ->
      socket
      |> change(Plans.answer(socket.assigns.path, block, answer), "Saved the answer.")
      |> bump_answer(block.index)
    end)
  end

  def handle_event("cancel_answer", %{"index" => index}, socket),
    do: {:noreply, bump_answer(socket, to_index(index))}

  def handle_event("delete_plan", _params, socket) do
    path = socket.assigns.path

    case Plans.delete(path) do
      {:ok, text} ->
        {:noreply,
         socket
         |> assign(
           plans: Plans.list(),
           path: nil,
           editing: nil,
           undo: %{path: path, before: text, after: nil, label: "Deleted #{path}."}
         )
         |> push_patch(to: "/plans")}

      {:error, reason} ->
        {:noreply, assign(socket, notice: "Could not delete the plan: #{inspect(reason)}")}
    end
  end

  def handle_event("undo", _params, %{assigns: %{undo: %{} = undo}} = socket) do
    case Plans.restore(undo.path, undo.before, undo.after) do
      :ok ->
        socket = assign(socket, undo: nil, editing: nil, plans: Plans.list())

        if undo.path == socket.assigns.path,
          do: {:noreply, load(socket)},
          else: {:noreply, push_patch(socket, to: "/plans/#{undo.path}")}

      {:error, :conflict} ->
        {:noreply,
         assign(socket,
           undo: nil,
           notice: "The file changed since then, so the change cannot be undone."
         )}

      {:error, reason} ->
        {:noreply, assign(socket, undo: nil, notice: "Could not undo: #{inspect(reason)}")}
    end
  end

  def handle_event("undo", _params, socket), do: {:noreply, socket}

  def handle_event("dismiss", _params, socket),
    do: {:noreply, assign(socket, undo: nil, notice: nil)}

  def handle_event("toggle_agent", _params, socket),
    do: {:noreply, update(socket, :show_agent, &(not &1))}

  def handle_event("plan_process_answers", _params, socket),
    do: {:noreply, send_plan(socket, :process_answers, &Prompts.process_answers/1)}

  def handle_event("plan_implement", params, socket) do
    prompt = &Prompts.implement(&1, params["section"], params["instructions"])
    {:noreply, send_plan(socket, :implement, prompt)}
  end

  def handle_event("plan_ask", %{"text" => text}, socket) do
    if String.trim(text) == "",
      do: {:noreply, socket},
      else: {:noreply, send_plan(socket, :ask, &Prompts.ask(&1, text))}
  end

  @impl true
  def handle_info({:plans_changed}, socket) do
    socket = assign(socket, plans: Plans.list())

    if socket.assigns.editing,
      do: {:noreply, assign(socket, stale: true)},
      else: {:noreply, load(socket)}
  end

  def handle_info({:agent, state}, socket), do: {:noreply, assign(socket, agent: state)}

  def handle_info(_msg, socket), do: {:noreply, socket}

  # The plan's path from the workspace, as the agent and the requests name it.
  defp plan_file(path), do: "plans/" <> path

  defp send_plan(%{assigns: %{path: nil}} = socket, _kind, _prompt), do: socket

  defp send_plan(socket, kind, prompt) do
    file = plan_file(socket.assigns.path)

    case Agent.ask(kind, prompt.(file), file: file) do
      {:ok, _id} -> socket |> update(:agent_form, &(&1 + 1)) |> assign(show_agent: true)
      {:error, :not_configured} -> assign(socket, notice: "No agent is configured.")
    end
  end

  # The `##` headings of a plan, as plain text, for Implement.
  defp sections(plan) do
    for %{kind: :heading, level: 2, text: text} <- plan.toc do
      text |> String.replace(~r/<[^>]*>/, "") |> unescape()
    end
  end

  defp unescape(text) do
    text
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&#39;", "'")
    |> String.replace("&amp;", "&")
  end

  defp with_block(socket, index, fun) do
    index = to_index(index)

    case socket.assigns.plan && Enum.find(socket.assigns.plan.blocks, &(&1.index == index)) do
      %{} = block -> {:noreply, fun.(block)}
      _ -> {:noreply, socket |> assign(editing: nil) |> load()}
    end
  end

  defp change(socket, {:ok, %{before: before, after: after_}}, label) do
    socket
    |> assign(
      editing: nil,
      notice: nil,
      undo: %{path: socket.assigns.path, before: before, after: after_, label: label}
    )
    |> load()
  end

  defp change(socket, {:error, :conflict}, _label) do
    socket
    |> assign(
      editing: nil,
      notice:
        "The block changed on disk before the save, so nothing was written. The plan is reloaded."
    )
    |> load()
  end

  defp change(socket, {:error, reason}, _label),
    do: assign(socket, notice: "Could not save: #{inspect(reason)}")

  # A new form id puts the stored answer back in the field.
  defp bump_answer(socket, index),
    do: update(socket, :answer_revs, &Map.update(&1, index, 1, fn n -> n + 1 end))

  defp to_index(index) when is_integer(index), do: index
  defp to_index(index) when is_binary(index), do: String.to_integer(index)

  defp load(%{assigns: %{path: nil}} = socket), do: assign(socket, plan: nil, error: nil)

  defp load(socket) do
    case Plans.load(socket.assigns.path) do
      {:ok, plan} ->
        assign(socket, plan: plan, error: nil, stale: false, page_title: plan.title)

      {:error, reason} ->
        assign(socket, plan: nil, error: error_text(reason), stale: false)
    end
  end

  defp error_text(:enoent), do: "There is no such plan."
  defp error_text(:not_markdown), do: "Only Markdown files (.md) are plans."
  defp error_text({:outside_library, _}), do: "That path is outside the plans directory."
  defp error_text(other), do: "The plan could not be rendered: #{inspect(other)}"

  @impl true
  def render(assigns) do
    assigns = assign(assigns, groups: Enum.chunk_by(assigns.plans, & &1.dir))

    ~H"""
    <div class="studio plans">
      <nav class="sidebar">
        <header>
          <h1><.link navigate="/" class="home">Pyro Studio</.link></h1>
        </header>
        <h2 class="plans-head">Plans</h2>
        <p :if={@plans == []} class="empty" id="plans-empty">
          No plans in <code>{Plans.dir()}</code>.
        </p>
        <section :for={group <- @groups} class="plan-group">
          <h3 :if={hd(group).dir != ""}>{hd(group).dir}</h3>
          <ul class="components">
            <li :for={p <- group}>
              <.link
                patch={"/plans/#{p.path}"}
                class={["component", "plan-link", p.path == @path && "selected"]}
                id={"plan-" <> slug(p.path)}
                title={p.path}
              >
                <span class="plan-title">{p.title}</span>
                <span
                  :if={p.open > 0}
                  class="plan-open-count"
                  id={"plan-open-" <> slug(p.path)}
                  title={"#{p.open} unanswered #{if p.open == 1, do: "question", else: "questions"}"}
                >
                  {p.open}
                </span>
              </.link>
            </li>
          </ul>
        </section>
      </nav>

      <main class="main plan-main">
        <header class="toolbar plan-toolbar">
          <UITheme.toggle mode={@ui_theme} />
          <button
            :if={@plan}
            type="button"
            id="plan-agent-toggle"
            aria-pressed={to_string(@show_agent)}
            phx-click="toggle_agent"
          >
            Agent
          </button>
        </header>

        <div :if={@undo || @notice} class="plan-bar" id="plan-bar" role="status">
          <span :if={@notice} class="plan-notice" id="plan-notice">{@notice}</span>
          <span :if={@undo} id="plan-undo-label">{@undo.label}</span>
          <button :if={@undo} type="button" id="plan-undo" phx-click="undo">Undo</button>
          <button type="button" class="link" phx-click="dismiss">Dismiss</button>
        </div>

        <p :if={@error} class="modal-error" id="plan-error">{@error}</p>

        <div :if={@plan} class="plan-layout">
          <nav :if={@plan.toc != []} class="plan-toc" id="plan-toc" aria-label="Contents">
            <h2>Contents</h2>
            <ol>
              <li
                :for={h <- @plan.toc}
                class={["toc-#{h.level}", h.kind == :question && "toc-question"]}
              >
                <a :if={h.kind == :heading} href={"#" <> h.id}>{Phoenix.HTML.raw(h.text)}</a>
                <a
                  :if={h.kind == :question}
                  href={"#" <> h.id}
                  id={"toc-" <> h.id}
                  data-state={if h.answered?, do: "answered", else: "open"}
                  title={if h.answered?, do: "Answered question", else: "Open question"}
                >
                  <span class="toc-question-mark" aria-hidden="true">?</span>
                  {h.title}
                  <span class="visually-hidden">
                    {if h.answered?, do: "(answered)", else: "(open)"}
                  </span>
                </a>
              </li>
            </ol>
          </nav>
          <article
            class="prose"
            id="plan"
            phx-hook="PlanBlocks"
            data-editing={@editing}
            data-path={@plan.path}
          >
            <header class="plan-meta">
              <code>plans/{@plan.path}</code>
              <span :if={@plan.mtime}>
                · updated {Calendar.strftime(@plan.mtime, "%b %-d, %H:%M")}
              </span>
              <span
                :if={@plan.questions.open + @plan.questions.answered > 0}
                class="plan-question-count"
                id="plan-question-count"
              >
                · {@plan.questions.answered} of {@plan.questions.open + @plan.questions.answered} questions answered
              </span>
              <span :if={@stale} class="plan-stale" id="plan-stale">
                · changed on disk; reloads after this edit
              </span>
              <button
                type="button"
                class="danger plan-delete"
                id="plan-delete"
                phx-click="delete_plan"
                data-confirm={"Delete plans/#{@plan.path}? You can undo it from this page."}
              >
                Delete plan
              </button>
            </header>

            <div
              :for={b <- @plan.blocks}
              class={["plan-block", "plan-block-#{b.kind}", @editing == b.index && "editing"]}
              id={"block-#{b.index}"}
              data-index={b.index}
            >
              <form
                :if={@editing == b.index}
                id={"block-form-#{b.index}"}
                class="block-editor"
                phx-submit="save_block"
              >
                <input type="hidden" name="index" value={b.index} />
                <textarea
                  name="source"
                  id={"block-source-#{b.index}"}
                  aria-label="Markdown of the block"
                  phx-hook="SubmitOnModEnter"
                  phx-keydown="cancel_edit"
                  phx-key="Escape"
                  phx-mounted={JS.focus()}
                  spellcheck="true"
                >{b.source}</textarea>
                <div class="block-editor-actions">
                  <button type="submit" class="primary">Save</button>
                  <button type="button" phx-click="cancel_edit">Cancel</button>
                  <span class="hint">Ctrl+Enter saves · Escape cancels · save it empty to delete</span>
                </div>
              </form>

              <%= if @editing != b.index do %>
                <div class="plan-block-tools">
                  <button
                    type="button"
                    phx-click="edit_block"
                    phx-value-index={b.index}
                    title="Edit this block"
                  >
                    Edit
                  </button>
                  <button
                    type="button"
                    class="danger"
                    phx-click="delete_block"
                    phx-value-index={b.index}
                    title="Delete this block"
                  >
                    Delete
                  </button>
                </div>
                <.question
                  :if={b.kind == :question}
                  block={b}
                  rev={Map.get(@answer_revs, b.index, 0)}
                />
                {if b.kind != :question, do: Phoenix.HTML.raw(b.html)}
              <% end %>
            </div>
          </article>
          <aside :if={@show_agent} class="plan-agent" id="plan-agent-aside">
            <.live_component
              module={AgentPanel}
              id="plan-agent"
              agent={@agent}
              session={Agent.session_key(file: plan_file(@plan.path))}
            >
              <div class="agent-actions">
                <button
                  type="button"
                  id="plan-process-answers"
                  phx-click="plan_process_answers"
                  disabled={@plan.questions.answered == 0}
                  title="Work the answered questions into the plan"
                >
                  Process answers ({@plan.questions.answered})
                </button>
              </div>
              <form
                id={"plan-implement-#{@agent_form}"}
                class="agent-ask-form plan-implement-form"
                phx-submit="plan_implement"
              >
                <select name="section" aria-label="What to implement">
                  <option value="">Whole plan</option>
                  <option :for={section <- sections(@plan)} value={section}>{section}</option>
                </select>
                <textarea
                  name="instructions"
                  rows="2"
                  placeholder="Instructions (optional)"
                  phx-hook="SubmitOnModEnter"
                  id={"plan-implement-text-#{@agent_form}"}
                ></textarea>
                <button type="submit">Implement</button>
              </form>
              <form id={"plan-ask-#{@agent_form}"} class="agent-ask-form" phx-submit="plan_ask">
                <textarea
                  name="text"
                  rows="2"
                  placeholder="Ask the agent about this plan"
                  phx-hook="SubmitOnModEnter"
                  id={"plan-ask-text-#{@agent_form}"}
                ></textarea>
                <button type="submit">Send</button>
              </form>
            </.live_component>
          </aside>
        </div>
      </main>
    </div>
    """
  end

  attr :block, :map, required: true
  attr :rev, :integer, required: true

  defp question(assigns) do
    ~H"""
    <section
      class="plan-question"
      data-state={if @block.answer, do: "answered", else: "open"}
      id={"question-#{@block.index}"}
    >
      <p class="plan-question-label">
        Question
        <span class={["badge", @block.answer && "ok"]}>
          {if @block.answer, do: "answered", else: "open"}
        </span>
      </p>
      <div class="plan-question-text">{Phoenix.HTML.raw(@block.html)}</div>
      <form
        id={"answer-#{@block.index}-#{@rev}"}
        class="plan-answer"
        phx-submit="save_answer"
      >
        <input type="hidden" name="index" value={@block.index} />
        <label for={"answer-text-#{@block.index}-#{@rev}"}>Answer</label>
        <textarea
          name="answer"
          id={"answer-text-#{@block.index}-#{@rev}"}
          phx-hook="SubmitOnModEnter"
          data-submit-chord="alt"
          placeholder="Your answer. Alt+Enter saves."
        >{@block.answer}</textarea>
        <div class="block-editor-actions">
          <button type="submit" class="primary">Save answer</button>
          <button type="button" phx-click="cancel_answer" phx-value-index={@block.index}>
            Cancel
          </button>
        </div>
      </form>
    </section>
    """
  end

  defp slug(path),
    do: path |> String.replace_suffix(".md", "") |> String.replace(~r/[^\w-]+/, "-")
end
