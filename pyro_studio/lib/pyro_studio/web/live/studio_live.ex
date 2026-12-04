defmodule Pyro.Studio.Web.StudioLive do
  @moduledoc """
  The Studio UI. A sidebar lists components with their compile status.
  The main pane shows each story's cells as iframes, the docs, and diagnostics.
  Generator results reload only the iframes of affected components.

  Tabs on the component page show the preview (the default) or code: the
  component's source and the files that each adapter generated for it
  (`Pyro.Studio.Code`). The tab and file are URL params (`?tab=`, `?file=`).
  The previews stay mounted, hidden, while a code tab is open.

  The toolbar has three controls:

    * The UI color mode: system, light or dark. The client keeps the choice in
      `localStorage` and the root layout applies it before first paint.
    * The preview theme: the story's own theme, or one theme from `stories.json`
      for every preview (`?theme=` on each iframe).
    * One select per design mode (density, contrast, ...): the default, or one
      value for every preview (`?density=compact` on each iframe).
    * Screen capture. Every connected view is a `Pyro.Studio.Capture` agent.
      *Enable capture* asks the browser to share this tab. Capture requests arrive as
      `{:pyro_capture_request, request}` and go to the `CaptureAgent` hook as the
      `"pyro:capture"` event. The hook renders the cell in the capture stage, captures it
      and uploads the result to `POST /capture/:id`.

  The agent panel sends requests to the coding agent that Studio runs over
  ACP (`Pyro.Studio.Agent`): *Fix diagnostics*, *Review component* and a
  free-form question. What the agent says and the tools it runs appear under
  each request, with buttons for its permission requests. *Cancel* withdraws
  a request.

  The annotations panel lists the selected component's annotations
  (`Pyro.Studio.Annotations`) with *Dismiss* and *Reopen*. The open ones go to
  the page as the `"studio:annotations"` event, and the `PreviewFrame` hooks
  pass them to the previews, which draw the markers. The toolbar's annotate key
  select (`AnnotateKey` hook) is client-only.
  """

  use Pyro.Studio.Web, :live_view

  alias Phoenix.LiveView.JS
  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.Capture
  alias Pyro.Studio.Agent
  alias Pyro.Studio.Web.AgentPanel
  alias Pyro.Studio.Code
  alias Pyro.Studio.Generator
  alias Pyro.Studio.Highlight
  alias Pyro.Studio.Library
  alias Pyro.Studio.Markdown
  alias Pyro.Studio.Scaffold

  on_mount Pyro.Studio.Web.UITheme

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Generator.subscribe()
      Agent.subscribe()
      Annotations.subscribe()
      Capture.register_agent(self())
    end

    {:ok,
     socket
     |> assign(
       stories: Library.stories(),
       result: Generator.latest(),
       versions: %{},
       console_errors: %{},
       overlay_hidden: false,
       running: false,
       preview_theme: nil,
       preview_modes: %{},
       preview_target: "live_view",
       capture: %{status: "off", method: nil, error: nil},
       capture_jobs: %{},
       agent: Agent.state(),
       ask_form: 0,
       annotations: [],
       new_component: nil,
       remove_component: nil,
       pending_create: nil,
       tab: "preview",
       code_tabs: [],
       code: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    components = socket.assigns.stories["components"]

    selected =
      case params["c"] && Library.component(socket.assigns.stories, params["c"]) do
        %{} = c -> c["name"]
        _ -> components |> List.first() |> then(&(&1 && &1["name"]))
      end

    {:noreply,
     socket
     |> assign(selected: selected, overlay_hidden: false)
     |> load_code(params["tab"], params["file"])
     |> load_annotations()}
  end

  # The code tabs of the selected component and the file that the open tab
  # shows. The preview tab ("preview") shows no file. A tab that the
  # component does not have falls back to the preview.
  defp load_code(socket, tab, file) do
    component =
      socket.assigns.selected &&
        Library.component(socket.assigns.stories, socket.assigns.selected)

    tabs = if component, do: Code.tabs(component), else: []

    case tab in Code.tab_ids() && Code.tab(tabs, tab) do
      %{} = code_tab ->
        entry = Code.file(code_tab, file)

        code =
          case Code.read(entry) do
            {:ok, contents} ->
              %{
                file: entry,
                lines: length(String.split(contents, "\n")),
                html: highlight(contents, entry.path),
                error: nil
              }

            {:error, reason} ->
              %{file: entry, lines: 0, html: nil, error: inspect(reason)}
          end

        assign(socket, tab: tab, code_tabs: tabs, code: code)

      _ ->
        assign(socket, tab: "preview", code_tabs: tabs, code: nil)
    end
  end

  # The selected component's annotations, for the list and for the previews.
  # The previews get the open ones through the PreviewFrame hooks.
  defp load_annotations(socket) do
    list =
      if socket.assigns.selected do
        try do
          Annotations.list(component: socket.assigns.selected)
        catch
          :exit, _ -> []
        end
      else
        []
      end

    socket = assign(socket, annotations: list)

    if connected?(socket) do
      push_event(socket, "studio:annotations", %{
        component: socket.assigns.selected,
        annotations: list |> Enum.filter(&Annotation.open?/1) |> Enum.map(&Annotation.marker/1)
      })
    else
      socket
    end
  end

  @impl true
  def handle_event("remove_component_open", _params, socket) do
    case socket.assigns.selected &&
           Library.component(socket.assigns.stories, socket.assigns.selected) do
      %{"module" => module} = component ->
        remove = %{
          module: module,
          source: Path.join("pyro_components", component["source"] || ""),
          error: nil,
          running: false
        }

        {:noreply, assign(socket, remove_component: remove)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("remove_component_close", _params, socket) do
    if socket.assigns.remove_component && socket.assigns.remove_component.running,
      do: {:noreply, socket},
      else: {:noreply, assign(socket, remove_component: nil)}
  end

  def handle_event("remove_component_confirm", _params, socket) do
    case socket.assigns.remove_component do
      %{running: false, module: module} ->
        socket =
          socket
          |> update(:remove_component, &%{&1 | running: true, error: nil})
          |> start_async(:remove, fn -> Scaffold.remove(module) end)

        {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("new_component_open", _params, socket) do
    form = %{
      "module" => module_prefix(socket.assigns.stories),
      "name" => "",
      "description" => "",
      "guide" => "",
      "from" => "",
      "prompt" => ""
    }

    {:noreply, assign(socket, new_component: %{form: form, error: nil, running: false})}
  end

  def handle_event("new_component_close", _params, socket) do
    if socket.assigns.new_component && socket.assigns.new_component.running,
      do: {:noreply, socket},
      else: {:noreply, assign(socket, new_component: nil)}
  end

  def handle_event("new_component_change", %{"component" => form}, socket) do
    {:noreply,
     update(socket, :new_component, &%{&1 | form: Map.merge(&1.form, form), error: nil})}
  end

  def handle_event("new_component_create", %{"component" => form}, socket) do
    case Scaffold.args(form) do
      {:error, message} ->
        {:noreply,
         update(socket, :new_component, &%{&1 | form: Map.merge(&1.form, form), error: message})}

      {:ok, _args, _info} ->
        socket =
          socket
          |> update(
            :new_component,
            &%{&1 | form: Map.merge(&1.form, form), error: nil, running: true}
          )
          |> start_async(:scaffold, fn -> {Scaffold.create(form), form} end)

        {:noreply, socket}
    end
  end

  def handle_event("regenerate", _params, socket) do
    Generator.request()
    {:noreply, assign(socket, running: true)}
  end

  def handle_event("toggle_overlay", _params, socket) do
    {:noreply, update(socket, :overlay_hidden, &(!&1))}
  end

  def handle_event("console_error", params, socket) do
    key = {params["component"], params["story"], params["cell"]}

    errors =
      Map.update(socket.assigns.console_errors, key, [params["message"]], fn list ->
        Enum.take(list ++ [params["message"]], -10)
      end)

    {:noreply, assign(socket, console_errors: errors)}
  end

  def handle_event("preview_target", %{"target" => target}, socket) do
    target =
      if target in Pyro.Studio.Web.PreviewController.targets(), do: target, else: "live_view"

    {:noreply, assign(socket, preview_target: target)}
  end

  def handle_event("preview_theme", %{"theme" => theme}, socket) do
    theme = if theme in (socket.assigns.stories["themes"] || []), do: theme
    {:noreply, assign(socket, preview_theme: theme)}
  end

  def handle_event("preview_mode", %{"mode" => mode} = params, socket) do
    modes =
      socket.assigns.preview_modes
      |> Map.put(mode, params["value"])
      |> then(&Library.valid_modes(socket.assigns.stories, &1))

    {:noreply, assign(socket, preview_modes: modes)}
  end

  def handle_event("capture_status", %{"status" => status} = params, socket)
      when status in ["off", "on", "ended"] do
    info = Map.take(params, ["method", "dpr", "features", "surface"])
    Capture.update_agent(self(), status, info)

    capture = %{status: status, method: params["method"], error: params["error"]}
    {:noreply, assign(socket, capture: capture)}
  end

  def handle_event("capture_status", _params, socket), do: {:noreply, socket}

  def handle_event("capture_done", %{"id" => id}, socket) do
    {:noreply, update(socket, :capture_jobs, &Map.delete(&1, id))}
  end

  def handle_event("agent_ask", %{"kind" => kind} = params, socket)
      when kind in ~w(fix review ask) do
    component =
      socket.assigns.selected &&
        Library.component(socket.assigns.stories, socket.assigns.selected)

    text = String.trim(params["text"] || "")

    if kind == "ask" and text == "" do
      {:noreply, socket}
    else
      diagnostics =
        (component && Generator.diagnostics_for(socket.assigns.result, component)) || []

      body = agent_request(kind, component, diagnostics, text)

      opts =
        if component,
          do: [component: component["module"], file: source_path(component)],
          else: []

      _ = Agent.ask(String.to_existing_atom(kind), body, opts)
      # A new form id clears the textarea after a send.
      {:noreply, update(socket, :ask_form, &(&1 + 1))}
    end
  end

  def handle_event("annotations_clear", _params, socket) do
    if socket.assigns.selected, do: Annotations.clear_closed(socket.assigns.selected)
    {:noreply, load_annotations(socket)}
  end

  def handle_event("annotation_dismiss", %{"id" => id}, socket) do
    case Annotations.dismiss(id, "dismissed in Studio") do
      {:ok, _} -> {:noreply, socket}
      {:error, _} -> {:noreply, load_annotations(socket)}
    end
  end

  def handle_event("annotation_reopen", %{"id" => id}, socket) do
    case Annotations.reopen(id) do
      {:ok, _} -> {:noreply, socket}
      {:error, _} -> {:noreply, load_annotations(socket)}
    end
  end

  @impl true
  def handle_async(:scaffold, {:ok, {{:ok, info}, form}}, socket) do
    # The generator runs next. When its result lists the new component, Studio
    # selects it and sends the prompt to Claude.
    Generator.request()
    prompt = String.trim(form["prompt"] || "")

    {:noreply,
     assign(socket,
       new_component: nil,
       running: true,
       pending_create: %{
         name: info.name,
         module: info.module,
         file: Path.join("pyro_components", info.file),
         prompt: prompt,
         from: form["from"]
       }
     )}
  end

  def handle_async(:scaffold, {:ok, {{:error, message}, _form}}, socket) do
    {:noreply, update(socket, :new_component, &(&1 && %{&1 | error: message, running: false}))}
  end

  def handle_async(:remove, {:ok, :ok}, socket) do
    Generator.request()
    {:noreply, socket |> assign(remove_component: nil, running: true) |> push_patch(to: "/")}
  end

  def handle_async(:remove, {:ok, {:error, message}}, socket) do
    {:noreply, update(socket, :remove_component, &(&1 && %{&1 | error: message, running: false}))}
  end

  def handle_async(:remove, {:exit, reason}, socket) do
    {:noreply,
     update(
       socket,
       :remove_component,
       &(&1 && %{&1 | error: "The task crashed: #{inspect(reason)}", running: false})
     )}
  end

  def handle_async(:scaffold, {:exit, reason}, socket) do
    {:noreply,
     update(
       socket,
       :new_component,
       &(&1 && %{&1 | error: "The task crashed: #{inspect(reason)}", running: false})
     )}
  end

  @impl true
  def handle_info({:generated, result, affected}, socket) do
    socket = finish_create(socket, result)
    old = socket.assigns.stories
    new = Library.stories()
    tags = affected_tags(old, new, affected)

    versions =
      Enum.reduce(tags, socket.assigns.versions, fn tag, acc ->
        Map.update(acc, tag, 1, &(&1 + 1))
      end)

    console_errors =
      socket.assigns.console_errors
      |> Enum.reject(fn {{name, _, _}, _} -> tag_of(new, name) in tags end)
      |> Map.new()

    # A code tab shows the files of the new run.
    file = socket.assigns.code && socket.assigns.code.file.path

    {:noreply,
     socket
     |> assign(
       stories: new,
       result: result,
       versions: versions,
       console_errors: console_errors,
       running: false
     )
     |> load_code(socket.assigns.tab, file)}
  end

  def handle_info({:pyro_capture_request, request}, socket) do
    label = Enum.map_join(~w(kind component story cell), " / ", &request[&1])

    {:noreply,
     socket
     |> update(:capture_jobs, &Map.put(&1, request["id"], label))
     |> push_event("pyro:capture", request)}
  end

  def handle_info({:agent, state}, socket), do: {:noreply, assign(socket, agent: state)}

  def handle_info({:annotation, %Annotation{component: component}}, socket) do
    if component == socket.assigns.selected,
      do: {:noreply, load_annotations(socket)},
      else: {:noreply, socket}
  end

  def handle_info({:annotations_cleared, component}, socket) do
    if component == socket.assigns.selected,
      do: {:noreply, load_annotations(socket)},
      else: {:noreply, socket}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # After a scaffold, select the new component and send the prompt, once.

  defp finish_create(%{assigns: %{pending_create: nil}} = socket, _result), do: socket

  defp finish_create(socket, result) do
    pending = socket.assigns.pending_create
    socket = assign(socket, pending_create: nil)

    socket =
      if pending.prompt == "" do
        socket
      else
        _ =
          Agent.ask(:create, create_request(pending, result),
            component: pending.module,
            file: pending.file
          )

        socket
      end

    push_patch(socket, to: "/?c=#{pending.name}")
  end

  @doc "The text of a `create` request: the new component, its file and the developer's prompt."
  def create_request(pending, result) do
    start =
      if pending.from in [nil, ""],
        do: "the blank component template",
        else: "a copy of #{pending.from}"

    status =
      case result do
        %{"status" => "ok"} ->
          "It compiles and generates."

        _ ->
          "The generator reported errors after the scaffold. Check them with the validate tool first."
      end

    "Studio just created the Pyro component #{pending.module} (source #{pending.file}) from #{start} with `mix pyro.gen.component`. " <>
      "#{status}\n\nBuild it out as the developer asks:\n\n#{pending.prompt}"
  end

  # The namespace of the library's components, such as "Pyro.Components.", to
  # prefill the module field.
  defp module_prefix(stories) do
    case stories["components"] do
      [%{"module" => module} | _] ->
        module |> String.split(".") |> Enum.drop(-1) |> Enum.map_join(&(&1 <> "."))

      _ ->
        ""
    end
  end

  @doc """
  The text of an agent request. It names the component and its source file,
  so the agent can start without asking where things are.
  """
  def agent_request(kind, component, diagnostics, text) do
    subject =
      if component,
        do:
          "the Pyro component #{component["module"]} (`<#{component["tag"]}>`, source #{source_path(component)})",
        else: "the Pyro component library"

    case kind do
      "fix" ->
        messages = Enum.map_join(diagnostics, "\n\n", &(&1["message"] || &1["why"] || ""))
        "Fix the generator errors in #{subject}. The generator reported:\n\n#{messages}"

      "review" ->
        "Review #{subject}. Look at its stories with the screenshot, contact_sheet and snapshot tools. " <>
          "Report the problems you find with the reply tool before you edit anything."

      "ask" ->
        "About #{subject}: #{text}"
    end
  end

  defp source_path(component), do: Library.source_path(component)

  @doc """
  Returns the tags whose iframes must reload: those the generator reports,
  plus those whose `stories.json` entry changed.
  """
  def affected_tags(old, new, affected) do
    all = Enum.map(new["components"], & &1["tag"])

    if affected == :all do
      all
    else
      by_tag = Map.new(old["components"], &{&1["tag"], &1})

      changed =
        Enum.filter(new["components"], &(by_tag[&1["tag"]] != &1)) |> Enum.map(& &1["tag"])

      Enum.uniq(Enum.to_list(affected) ++ changed)
    end
  end

  defp tag_of(stories, name) do
    case Library.component(stories, name || "") do
      %{"tag" => tag} -> tag
      _ -> nil
    end
  end

  @impl true
  def render(assigns) do
    component = assigns.selected && Library.component(assigns.stories, assigns.selected)
    diagnostics = component && Generator.diagnostics_for(assigns.result, component)
    status = component && Generator.status_for(assigns.result, component)

    assigns =
      assign(assigns,
        component: component,
        diagnostics: diagnostics || [],
        status: status,
        orphans: orphan_diagnostics(assigns.result, assigns.stories)
      )

    ~H"""
    <div class="studio">
      <div
        :if={@remove_component}
        class="modal-backdrop"
        id="remove-component"
        phx-window-keydown="remove_component_close"
        phx-key="Escape"
      >
        <div
          class="modal"
          role="alertdialog"
          aria-modal="true"
          aria-labelledby="remove-component-title"
        >
          <h2 id="remove-component-title">Remove {@remove_component.module}?</h2>
          <p>
            Studio runs <code>mix pyro.remove.component</code>. It deletes
            <code>{@remove_component.source}</code>
            and its controller file, and takes the module out of the library.
            The next generator run removes its generated files.
          </p>
          <p>Undo it with git if you need the component back.</p>
          <p :if={@remove_component.error} class="modal-error" id="remove-component-error">
            {@remove_component.error}
          </p>
          <footer>
            <button
              type="button"
              phx-click="remove_component_close"
              disabled={@remove_component.running}
              phx-mounted={JS.focus()}
            >
              Cancel
            </button>
            <button
              type="button"
              class="danger"
              id="remove-component-confirm"
              phx-click="remove_component_confirm"
              disabled={@remove_component.running}
            >
              {if @remove_component.running, do: "Removing…", else: "Remove"}
            </button>
          </footer>
        </div>
      </div>

      <div
        :if={@new_component}
        class="modal-backdrop"
        id="new-component"
        phx-window-keydown="new_component_close"
        phx-key="Escape"
      >
        <div class="modal" role="dialog" aria-modal="true" aria-labelledby="new-component-title">
          <h2 id="new-component-title">New component</h2>
          <form
            id="new-component-form"
            phx-change="new_component_change"
            phx-submit="new_component_create"
          >
            <label>
              Module
              <input
                name="component[module]"
                value={@new_component.form["module"]}
                placeholder="Pyro.Components.Card"
                autocomplete="off"
                required
                phx-mounted={JS.focus()}
              />
            </label>
            <label>
              Name <span class="hint">snake_case; empty uses the module</span>
              <input
                name="component[name]"
                value={@new_component.form["name"]}
                placeholder="card"
                autocomplete="off"
              />
            </label>
            <label>
              Start from
              <select name="component[from]">
                <option value="" selected={@new_component.form["from"] == ""}>Blank template</option>
                <option
                  :for={c <- @stories["components"]}
                  value={c["module"]}
                  selected={@new_component.form["from"] == c["module"]}
                >
                  Copy of {c["module"]}
                </option>
              </select>
            </label>
            <label>
              Description <span class="hint">one line</span>
              <input
                name="component[description]"
                value={@new_component.form["description"]}
                autocomplete="off"
              />
            </label>
            <label>
              Guide <span class="hint">when to use it</span>
              <textarea name="component[guide]" rows="3">{@new_component.form["guide"]}</textarea>
            </label>
            <label>
              Prompt for the agent
              <span class="hint">optional; sent after the component is generated</span>
              <textarea
                name="component[prompt]"
                id="new-component-prompt"
                rows="3"
                placeholder="A card with a header slot, an image slot and a footer for actions…"
              >{@new_component.form["prompt"]}</textarea>
            </label>
            <p :if={@new_component.error} class="modal-error" id="new-component-error">
              {@new_component.error}
            </p>
            <p
              :if={@new_component.form["prompt"] not in [nil, ""] and not @agent.configured?}
              class="hint"
            >
              No agent is configured, so the prompt is not sent. See Pyro.Studio.Agent.
            </p>
            <footer>
              <button type="button" phx-click="new_component_close" disabled={@new_component.running}>
                Cancel
              </button>
              <button type="submit" class="primary" disabled={@new_component.running}>
                {if @new_component.running, do: "Creating…", else: "Create"}
              </button>
            </footer>
          </form>
        </div>
      </div>

      <nav class="sidebar">
        <header>
          <h1>Pyro Studio</h1>
          <div class="sidebar-actions">
            <.link navigate="/design" id="design-open" class="button-link">Design</.link>
            <.link navigate="/plans" id="plans-open" class="button-link">Plans</.link>
            <button type="button" id="new-component-open" phx-click="new_component_open">
              New component
            </button>
            <button phx-click="regenerate" class={["regen", @running && "running"]}>
              {if @running, do: "Generating…", else: "Regenerate"}
            </button>
          </div>
        </header>
        <p :if={@result} class={["run", @result["status"]]}>
          Last run: {@result["status"]}
          <span :if={@result["ran_at"]}>at {short_time(@result["ran_at"])}</span>
        </p>
        <p :if={is_nil(@result)} class="run">No generator run yet.</p>
        <ul class="components">
          <li :for={c <- @stories["components"]}>
            <.link
              patch={tab_path(c, @tab)}
              class={["component", c["name"] == @selected && "selected"]}
              id={"nav-#{c["name"]}"}
            >
              <span class="tag">{c["tag"]}</span>
              <span class={["badge", Generator.status_for(@result, c)]}>
                {Generator.status_for(@result, c)}
              </span>
            </.link>
          </li>
        </ul>
        <p :if={@stories["components"] == []} class="empty">
          No components found in stories.json. Run the generator.
        </p>
      </nav>

      <main class="main">
        <header class="toolbar">
          <Pyro.Studio.Web.UITheme.toggle mode={@ui_theme} />

          <form id="preview-target" phx-change="preview_target" class="preview-theme">
            <label>
              Target
              <select name="target">
                <option value="live_view" selected={@preview_target == "live_view"}>LiveView</option>
                <option value="solid" selected={@preview_target == "solid"}>Solid</option>
              </select>
            </label>
          </form>

          <form id="preview-theme" phx-change="preview_theme" class="preview-theme">
            <label>
              Preview theme
              <select name="theme">
                <option value="" selected={is_nil(@preview_theme)}>Story theme</option>
                <option
                  :for={theme <- @stories["themes"] || []}
                  value={theme}
                  selected={@preview_theme == theme}
                >
                  {theme}
                </option>
              </select>
            </label>
          </form>

          <form
            :for={mode <- @stories["modes"] || []}
            id={"preview-mode-#{mode["name"]}"}
            phx-change="preview_mode"
            class="preview-theme"
          >
            <input type="hidden" name="mode" value={mode["name"]} />
            <label>
              {String.capitalize(mode["name"])}
              <select name="value">
                <option value="" selected={is_nil(@preview_modes[mode["name"]])}>
                  {mode["default"]}
                </option>
                <option
                  :for={value <- mode["values"]}
                  :if={value != mode["default"]}
                  value={value}
                  selected={@preview_modes[mode["name"]] == value}
                >
                  {value}
                </option>
              </select>
            </label>
          </form>

          <label
            class="annotate-key"
            title="Hold this key over a preview, then click an element or drag a region"
          >
            Annotate key
            <select id="annotate-key" phx-hook="AnnotateKey" phx-update="ignore">
              <option value="alt">Alt / Option</option>
              <option value="shift-alt">Shift+Alt</option>
              <option value="meta">Meta / Cmd</option>
            </select>
          </label>

          <span
            id="agent-status"
            class={["agent-status", @agent.status == :ready && "on"]}
            title={@agent.error || "The coding agent that Studio runs over ACP"}
          >
            Agent: {agent_label(@agent)}
          </span>

          <div
            id="capture-agent"
            phx-hook="CaptureAgent"
            class={["capture", "capture-#{@capture.status}"]}
          >
            <span id="capture-status" class="capture-status" data-status={@capture.status}>
              Capture: {capture_label(@capture)}
            </span>
            <button :if={@capture.status != "on"} type="button" data-capture-enable>
              Enable capture
            </button>
            <button :if={@capture.status == "on"} type="button" data-capture-stop>
              Stop capture
            </button>
            <span :if={@capture_jobs != %{}} class="capture-jobs" id="capture-jobs">
              {@capture_jobs |> Map.values() |> Enum.join(", ")}
            </span>
            <span :if={@capture.error} class="capture-error" id="capture-error">
              {@capture.error}
            </span>
          </div>
        </header>

        <section :if={@orphans != []} class="banner" id="global-diagnostics">
          <h2>Generator diagnostics</h2>
          <.diagnostic :for={d <- @orphans} diagnostic={d} />
        </section>

        <div :if={@component} id={"component-#{@component["name"]}"} class="component-view">
          <header class="component-header">
            <h2>
              <code>&lt;{@component["tag"]}&gt;</code>
              <span class={["badge", @status]}>{@status}</span>
            </h2>
            <p class="module">{@component["module"]} · {@component["source"]}</p>
            <button
              type="button"
              class="danger"
              id="remove-component-open"
              phx-click="remove_component_open"
            >
              Remove…
            </button>
          </header>

          <nav class="component-tabs" id="component-tabs" aria-label="Component views">
            <.link
              patch={tab_path(@component, "preview")}
              id="tab-preview"
              aria-current={@tab == "preview" && "page"}
            >
              Preview
            </.link>
            <.link
              :for={t <- @code_tabs}
              patch={tab_path(@component, t.id)}
              id={"tab-#{t.id}"}
              aria-current={@tab == t.id && "page"}
            >
              {t.label}
            </.link>
          </nav>

          <section :if={@code} class="code-view" id="code-view">
            <nav
              :if={length(Code.tab(@code_tabs, @tab).files) > 1}
              class="code-files"
              aria-label="Files"
            >
              <.link
                :for={f <- Code.tab(@code_tabs, @tab).files}
                patch={tab_path(@component, @tab, f.path)}
                aria-current={f.path == @code.file.path && "page"}
              >
                {f.label}
              </.link>
            </nav>
            <p class="code-path">
              <span
                id="code-path"
                class="loc"
                phx-hook="CopyLocation"
                data-location={Code.absolute(@code.file)}
                title="Click to copy the absolute path"
              >
                {code_root(@code.file)}/{@code.file.path}
              </span>
              <span class="meta">{@code.lines} lines</span>
            </p>
            <p :if={@code.error} class="modal-error" id="code-error">
              Could not read the file: {@code.error}
            </p>
            <div :if={!@code.error} id="code-contents" class="code-contents">{@code.html}</div>
          </section>

          <div class="preview-pane" id="preview-pane" hidden={@tab != "preview"}>
            <section class="docs">
              <div
                :if={@component["description"]}
                class="description markdown"
                id="component-description"
              >
                {Markdown.html(@component["description"])}
              </div>
              <details :if={@component["guide"] not in [nil, ""]} open>
                <summary>Guide</summary>
                <div class="guide markdown" id="component-guide">
                  {Markdown.html(@component["guide"])}
                </div>
              </details>
              <p :if={(@component["parts"] || []) != []} class="parts">
                Parts: <code :for={p <- @component["parts"]}>{p}</code>
              </p>
            </section>

            <div class="side-panels">
              <.live_component
                module={AgentPanel}
                id="agent-panel"
                agent={@agent}
                session={Agent.session_key(component: @component["module"])}
              >
                <div class="agent-actions">
                  <button
                    :if={@diagnostics != []}
                    type="button"
                    id="agent-fix"
                    phx-click="agent_ask"
                    phx-value-kind="fix"
                  >
                    Fix diagnostics
                  </button>
                  <button
                    type="button"
                    id="agent-review"
                    phx-click="agent_ask"
                    phx-value-kind="review"
                  >
                    Review component
                  </button>
                </div>
                <form id={"agent-ask-#{@ask_form}"} class="agent-ask-form" phx-submit="agent_ask">
                  <input type="hidden" name="kind" value="ask" />
                  <textarea
                    name="text"
                    rows="2"
                    placeholder="Ask the agent about this component"
                    phx-hook="SubmitOnModEnter"
                    id={"agent-ask-text-#{@ask_form}"}
                  ></textarea>
                  <button type="submit">Send</button>
                </form>
              </.live_component>

              <section class="annotations" id="annotations-panel">
                <h3 class="panel-head">
                  Annotations
                  <button
                    :if={Enum.any?(@annotations, &(not Annotation.open?(&1)))}
                    type="button"
                    class="link"
                    id="annotations-clear"
                    phx-click="annotations_clear"
                    data-confirm="Delete the resolved and dismissed annotations of this component, with their pictures?"
                  >
                    Clear closed
                  </button>
                </h3>
                <p :if={@annotations == []} class="annotations-empty">
                  Hold {annotate_hint()} over a preview, then click an element or drag a region.
                </p>
                <ol :if={@annotations != []} class="annotation-list" id="annotation-list">
                  <li
                    :for={a <- @annotations}
                    class={["annotation", a.status, a.question && "question"]}
                    id={"annotation-#{a.id}"}
                  >
                    <p class="annotation-head">
                      <span class="annotation-number">#{a.number}</span>
                      <span class="annotation-status">{a.status}</span>
                      <span :if={a.delivery == "queued"} class="annotation-queued">queued</span>
                      <span :if={a.question} class="annotation-question">question</span>
                      <span class="annotation-where">{a.story} / {a.cell}</span>
                      <span :if={a.image} class="annotation-image">image</span>
                      <button
                        :if={Annotation.open?(a)}
                        type="button"
                        phx-click="annotation_dismiss"
                        phx-value-id={a.id}
                      >
                        Dismiss
                      </button>
                      <button
                        :if={not Annotation.open?(a)}
                        type="button"
                        phx-click="annotation_reopen"
                        phx-value-id={a.id}
                      >
                        Reopen
                      </button>
                    </p>
                    <p class="annotation-comment">{a.comment}</p>
                    <p :if={a.elements != []} class="annotation-path">
                      <code>{hd(a.elements)["path"]}</code>
                    </p>
                    <p
                      :for={m <- a.thread}
                      class={["annotation-message", m["role"], m["status"]]}
                    >
                      <span class="annotation-role">{m["role"]}</span> {m["text"]}
                    </p>
                  </li>
                </ol>
              </section>
            </div>

            <section class="previews">
              <div
                :if={@status == "error" and @diagnostics != [] and not @overlay_hidden}
                class="overlay"
                id="diagnostics-overlay"
              >
                <header>
                  <strong>{length(@diagnostics)} diagnostic(s). Showing the last good render.</strong>
                  <button phx-click="toggle_overlay">Hide</button>
                </header>
                <.diagnostic :for={d <- @diagnostics} diagnostic={d} />
              </div>
              <button
                :if={@status == "error" and @diagnostics != [] and @overlay_hidden}
                phx-click="toggle_overlay"
                class="show-overlay"
              >
                Show diagnostics
              </button>

              <article :for={story <- @component["stories"] || []} class="story">
                <h3>{story["name"]}</h3>
                <p :if={story["description"]} class="story-description">{story["description"]}</p>
                <div class="cells">
                  <figure :for={cell <- story["cells"] || []} class="cell">
                    <figcaption>
                      {cell["label"] || cell["id"]}
                      <span class="meta">
                        {cell["theme"]} · {cell["state"]} ·
                        <a
                          href={
                            preview_src(
                              @component,
                              story,
                              cell,
                              @versions,
                              @preview_theme,
                              @preview_modes,
                              @preview_target
                            )
                          }
                          target="_blank"
                          rel="noopener"
                          title="Open this story full size in a new tab"
                        >Open</a>
                      </span>
                    </figcaption>
                    <iframe
                      id={"frame-#{@component["name"]}-#{story["name"]}-#{cell["id"]}"}
                      phx-hook="PreviewFrame"
                      src={
                        preview_src(
                          @component,
                          story,
                          cell,
                          @versions,
                          @preview_theme,
                          @preview_modes,
                          @preview_target
                        )
                      }
                      title={"#{@component["tag"]} #{story["name"]} #{cell["id"]}"}
                      loading="lazy"
                    ></iframe>
                    <ul
                      :if={errors = @console_errors[{@component["name"], story["name"], cell["id"]}]}
                      class="console-errors"
                    >
                      <li :for={e <- errors}>{e}</li>
                    </ul>
                  </figure>
                </div>
              </article>
            </section>
          </div>
        </div>

        <p :if={is_nil(@component)} class="empty">Select a component.</p>
      </main>

      <aside id="capture-stage" class="capture-stage" phx-update="ignore">
        <div data-stage data-state="off" class="stage">
          <p class="stage-head">Capture stage · <span data-stage-label>idle</span></p>
          <div data-stage-viewport class="stage-viewport">
            <i data-stage-tick class="stage-tick"></i>
          </div>
        </div>
      </aside>
    </div>
    """
  end

  # The highlighted HTML of a file (Lumis escapes the source). A file that
  # Lumis cannot render shows as plain, escaped text.
  defp highlight(contents, path) do
    case Highlight.html(contents, path) do
      {:ok, html} ->
        Phoenix.HTML.raw(html)

      {:error, _} ->
        Phoenix.HTML.raw([
          ~s(<pre class="lumis code"><code>),
          Phoenix.HTML.html_escape(contents) |> Phoenix.HTML.safe_to_string(),
          "</code></pre>"
        ])
    end
  end

  # The URL of a component tab. The preview tab is the bare component URL.
  defp tab_path(component, tab, file \\ nil) do
    query =
      [c: component["name"], tab: tab != "preview" && tab, file: file]
      |> Enum.filter(fn {_, v} -> v end)

    "/?" <> URI.encode_query(query)
  end

  defp code_root(%{root: :library}), do: Path.basename(Pyro.Studio.library_path())
  defp code_root(%{root: :dist}), do: Path.basename(Pyro.Studio.dist_path())

  defp annotate_hint, do: "the annotate key (Alt by default)"

  defp capture_label(%{status: "on", method: method}) when is_binary(method),
    do: "on (#{method} crop)"

  defp capture_label(%{status: "on"}), do: "on"
  defp capture_label(%{status: "ended"}), do: "track ended"
  defp capture_label(_), do: "off"

  attr :diagnostic, :map, required: true

  defp diagnostic(assigns) do
    assigns = assign(assigns, location: location(assigns.diagnostic))

    ~H"""
    <div class={["diagnostic", @diagnostic["severity"]]}>
      <p class="head">
        <span class="severity">{@diagnostic["severity"]}</span>
        <code :if={@diagnostic["code"]} class="code">{@diagnostic["code"]}</code>
        <span
          :if={@location}
          id={"loc-#{:erlang.phash2(@diagnostic)}"}
          class="loc"
          phx-hook="CopyLocation"
          data-location={absolute_location(@diagnostic)}
          title="Click to copy"
        >
          {@location}
        </span>
      </p>
      <pre class="message">{@diagnostic["message"]}</pre>
    </div>
    """
  end

  defp location(%{"file" => file} = d) when is_binary(file) do
    [file, d["line"], d["column"]] |> Enum.reject(&is_nil/1) |> Enum.join(":")
  end

  defp location(_), do: nil

  defp absolute_location(d) do
    file = Path.expand(d["file"], Pyro.Studio.library_path())
    [file, d["line"], d["column"]] |> Enum.reject(&is_nil/1) |> Enum.join(":")
  end

  defp preview_src(component, story, cell, versions, theme, modes, target) do
    v = Map.get(versions, component["tag"], 0)

    Pyro.Studio.preview_path(
      component["name"],
      story["name"],
      cell["id"],
      [target: target, theme: theme] ++ Enum.sort(modes) ++ [v: v]
    )
  end

  defp orphan_diagnostics(nil, _stories), do: []

  defp orphan_diagnostics(result, stories) do
    owned =
      stories["components"]
      |> Enum.flat_map(&Generator.diagnostics_for(result, &1))
      |> MapSet.new()

    Enum.reject(result["diagnostics"] || [], &MapSet.member?(owned, &1))
  end

  defp agent_label(%{configured?: false}), do: "not configured"

  defp agent_label(%{name: name, status: status, queued: queued}) do
    state =
      case status do
        :off -> "starts with the first request"
        :starting -> "starting"
        :ready -> "ready"
        :failed -> "stopped"
      end

    queue = if queued > 0, do: " · #{queued} queued", else: ""
    "#{name}, #{state}#{queue}"
  end

  defp short_time(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, dt, _} -> dt |> DateTime.to_time() |> Time.truncate(:second) |> Time.to_string()
      _ -> iso
    end
  end
end
