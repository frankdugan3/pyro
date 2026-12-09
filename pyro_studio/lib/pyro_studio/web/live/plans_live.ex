defmodule Pyro.Studio.Web.PlansLive do
  @moduledoc """
  The plans reader at `/plans` and `/plans/<path>`: a list of the plans, the
  selected plan and its table of contents (`Pyro.Studio.Plans`).

  The plan renders block by block, so each block can be edited and deleted:

    * Click a block (or its **Edit** button) to edit its Markdown. **Save**
      (or Ctrl+Enter) writes it; **Cancel** (or Escape) drops the change. A
      block saved empty is deleted. One block is edited at a time.
    * A table opens in a grid editor (`Pyro.Studio.Plans.Table`): an input
      per cell, an alignment per column (Default, Left, Center, Right), and
      buttons that add and remove rows and columns. Enter moves down a
      column. **Save** writes the table as padded GFM Markdown; a table
      saved unchanged keeps its text. **Edit as text** switches to the
      Markdown, with the grid's changes in it.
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
  alias Pyro.Studio.Plans.Table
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
       table: nil,
       edit_source: nil,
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
      else: {:noreply, start_edit(socket, to_index(index))}
  end

  def handle_event("cancel_edit", _params, socket),
    do: {:noreply, socket |> assign(editing: nil, table: nil) |> load()}

  def handle_event("save_block", %{"index" => index, "source" => source}, socket) do
    with_block(socket, index, fn block ->
      label = if String.trim(source) == "", do: "Deleted a block.", else: "Saved the block."
      change(socket, Plans.update_block(socket.assigns.path, block, source), label)
    end)
  end

  # The table editor. The form's change events keep `table` up to date, so
  # the row and column buttons work on what is typed.
  def handle_event("table_" <> _, _params, %{assigns: %{table: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("table_" <> _, _params, %{assigns: %{editing: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("table_change", params, socket),
    do: {:noreply, update(socket, :table, &Table.merge_params(&1, params))}

  def handle_event("table_add_row", %{"at" => at}, socket) do
    at = to_index(at)
    {:noreply, socket |> update(:table, &Table.add_row(&1, at)) |> focus_cell(at + 1, 0)}
  end

  def handle_event("table_remove_row", %{"row" => row}, socket) do
    row = to_index(row)
    socket = update(socket, :table, &Table.remove_row(&1, row))
    {:noreply, focus_cell(socket, min(row + 1, length(socket.assigns.table.rows)), 0)}
  end

  def handle_event("table_add_column", %{"at" => at}, socket) do
    at = to_index(at)
    {:noreply, socket |> update(:table, &Table.add_column(&1, at)) |> focus_cell(0, at)}
  end

  def handle_event("table_remove_column", %{"column" => column}, socket) do
    column = to_index(column)
    socket = update(socket, :table, &Table.remove_column(&1, column))
    {:noreply, focus_cell(socket, 0, min(column, length(socket.assigns.table.header) - 1))}
  end

  def handle_event("table_as_text", _params, socket) do
    with_block(socket, socket.assigns.editing, fn block ->
      assign(socket, table: nil, edit_source: table_source(block, socket.assigns.table))
    end)
  end

  def handle_event("table_save", %{"index" => index} = params, socket) do
    table = Table.merge_params(socket.assigns.table, params)

    with_block(socket, index, fn block ->
      source = table_source(block, table)
      change(socket, Plans.update_block(socket.assigns.path, block, source), "Saved the table.")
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

  # A table block opens in the grid editor (`table`); another block, or a
  # table that does not parse, opens as Markdown text. `edit_source` is the
  # text the text editor starts with, when it is not the block's source.
  defp start_edit(socket, index) do
    block = socket.assigns.plan && Enum.find(socket.assigns.plan.blocks, &(&1.index == index))

    table =
      with %{kind: :table, source: source} <- block,
           {:ok, table} <- Table.parse(source),
           do: table,
           else: (_ -> nil)

    assign(socket, editing: index, table: table, edit_source: nil, notice: nil)
  end

  # The Markdown of an edited table. An unchanged table keeps its source as
  # it is, so a save without changes does not reformat it.
  defp table_source(block, table) do
    if Table.parse(block.source) == {:ok, table},
      do: block.source,
      else: Table.to_markdown(table)
  end

  # Focuses a cell of the table editor after the grid changed (row 0 is the
  # header). The PlanTable hook does it after the patch.
  defp focus_cell(socket, row, column),
    do:
      push_event(socket, "plan-table-focus", %{id: cell_id(socket.assigns.editing, row, column)})

  defp cell_id(index, row, column), do: "table-#{index}-cell-#{row}-#{column}"

  defp change(socket, {:ok, %{before: before, after: after_}}, label) do
    socket
    |> assign(
      editing: nil,
      table: nil,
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
              <.table_editor :if={@editing == b.index && @table} index={b.index} table={@table} />

              <form
                :if={@editing == b.index && !@table}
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
                >{@edit_source || b.source}</textarea>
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

  attr :index, :integer, required: true
  attr :table, Table, required: true

  # The grid editor of a table block: an input per cell, an alignment radio
  # group and buttons per column, buttons per row. Row 0 of the cell ids is
  # the header. The PlanTable hook moves Enter down a column, saves on
  # Ctrl+Enter and cancels on Escape.
  defp table_editor(assigns) do
    assigns =
      assign(assigns,
        columns: Enum.with_index(assigns.table.header),
        rows: Enum.with_index(assigns.table.rows, 1)
      )

    ~H"""
    <form
      id={"block-table-#{@index}"}
      class="block-editor table-editor"
      phx-change="table_change"
      phx-submit="table_save"
      phx-hook="PlanTable"
    >
      <input type="hidden" name="index" value={@index} />
      <div class="table-editor-scroll">
        <table class="table-editor-grid">
          <thead>
            <tr class="table-editor-columns">
              <td :for={{_, c} <- @columns}>
                <fieldset class="table-align" id={"table-#{@index}-align-#{c}"}>
                  <legend class="visually-hidden">
                    Alignment of column {column_name(@table, c)}
                  </legend>
                  <label :for={align <- Table.aligns()} title={align_label(align)}>
                    <input
                      type="radio"
                      name={"align[#{c}]"}
                      value={align}
                      checked={Enum.at(@table.align, c) == align}
                    />
                    <span aria-hidden="true">{align_glyph(align)}</span>
                    <span class="visually-hidden">{align_label(align)}</span>
                  </label>
                </fieldset>
                <span class="table-editor-tools">
                  <button
                    type="button"
                    phx-click="table_add_column"
                    phx-value-at={c + 1}
                    aria-label={"Add column after #{column_name(@table, c)}"}
                    title="Add a column after this one"
                  >
                    +
                  </button>
                  <button
                    type="button"
                    class="danger"
                    phx-click="table_remove_column"
                    phx-value-column={c}
                    disabled={length(@table.header) == 1}
                    aria-label={"Remove column #{column_name(@table, c)}"}
                    title="Remove this column"
                  >
                    ×
                  </button>
                </span>
              </td>
              <td></td>
            </tr>
            <tr>
              <th :for={{text, c} <- @columns} scope="col">
                <input
                  type="text"
                  id={cell_id(@index, 0, c)}
                  name={"head[#{c}]"}
                  value={text}
                  class={"align-#{Enum.at(@table.align, c)}"}
                  data-row="0"
                  data-col={c}
                  aria-label={"Header of column #{c + 1}"}
                  phx-mounted={c == 0 && JS.focus()}
                  autocomplete="off"
                />
              </th>
              <td class="table-editor-tools">
                <button
                  type="button"
                  phx-click="table_add_row"
                  phx-value-at="0"
                  aria-label="Add row after the header"
                  title="Add a row after the header"
                >
                  +
                </button>
              </td>
            </tr>
          </thead>
          <tbody>
            <tr :for={{row, r} <- @rows}>
              <td :for={{text, c} <- Enum.with_index(row)}>
                <input
                  type="text"
                  id={cell_id(@index, r, c)}
                  name={"cell[#{r - 1}][#{c}]"}
                  value={text}
                  class={"align-#{Enum.at(@table.align, c)}"}
                  data-row={r}
                  data-col={c}
                  aria-label={"Row #{r}, #{column_name(@table, c)}"}
                  autocomplete="off"
                />
              </td>
              <td class="table-editor-tools">
                <button
                  type="button"
                  phx-click="table_add_row"
                  phx-value-at={r}
                  aria-label={"Add row after row #{r}"}
                  title="Add a row after this one"
                >
                  +
                </button>
                <button
                  type="button"
                  class="danger"
                  phx-click="table_remove_row"
                  phx-value-row={r - 1}
                  aria-label={"Remove row #{r}"}
                  title="Remove this row"
                >
                  ×
                </button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="block-editor-actions">
        <button type="button" phx-click="table_add_row" phx-value-at={length(@table.rows)}>
          Add row
        </button>
        <button type="button" phx-click="table_add_column" phx-value-at={length(@table.header)}>
          Add column
        </button>
        <button type="submit" class="primary">Save</button>
        <button type="button" phx-click="cancel_edit">Cancel</button>
        <button type="button" class="link" phx-click="table_as_text">Edit as text</button>
        <span class="hint">Enter moves down · Ctrl+Enter saves · Escape cancels</span>
      </div>
    </form>
    """
  end

  # A column by its header text, or by its number when the header is empty.
  defp column_name(table, column) do
    case table.header |> Enum.at(column, "") |> String.trim() do
      "" -> "#{column + 1}"
      name -> name
    end
  end

  defp align_label(:none), do: "Default"
  defp align_label(:left), do: "Left"
  defp align_label(:center), do: "Center"
  defp align_label(:right), do: "Right"

  defp align_glyph(:none), do: "–"
  defp align_glyph(:left), do: "L"
  defp align_glyph(:center), do: "C"
  defp align_glyph(:right), do: "R"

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
