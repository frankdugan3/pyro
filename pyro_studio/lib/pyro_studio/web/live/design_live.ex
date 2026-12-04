defmodule Pyro.Studio.Web.DesignLive do
  @moduledoc """
  The design page at `/design`: the library's design file
  (`Pyro.Studio.Design`), shown and edited as a draft.

  Every value of the file has an input (`Pyro.Studio.Web.DesignForm`, from
  the specs of `Pyro.Studio.Design.Schema`), one tab per section: General,
  Ladder, Roles, Themes, Scales, Modes, Intents, Concepts, Icons, Functions
  and Motion. A design that extends another (`"extends"`) shows the
  effective design: what it inherits is marked as inherited, a change
  overrides it in the file, and Reset drops the override
  (`Pyro.Studio.Design.Inherit`). Roles, ladder steps, separations and tints show their colors
  in every theme, from the last build, and each icon shows its path. Every
  documented value has its description and guide as inputs, and an item
  shows its description next to its name. **Contrast** lists every pair that the
  design must meet, lowest margin first. **Source** shows the file as JSON,
  highlighted by Lumis; it is not editable.

  Every change edits the draft and builds it at once, so the page shows the
  result before anything is written. **Save** writes the file and runs the
  generator; **Revert** goes back to the file. A draft with errors or failed
  checks cannot be saved.
  """

  use Pyro.Studio.Web, :live_view

  alias Pyro.Studio.Design
  alias Pyro.Studio.Design.Inherit
  alias Pyro.Studio.Design.Schema
  alias Pyro.Studio.Generator
  alias Pyro.Studio.Highlight
  alias Pyro.Studio.Web.DesignForm
  alias Pyro.Studio.Web.UITheme

  on_mount UITheme

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Generator.subscribe()

    socket =
      assign(socket,
        page_title: "Design",
        generating: false,
        generated: nil,
        notice: nil,
        tab: "general"
      )

    {:ok, load_file(socket)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tabs = Enum.map(tabs(), &elem(&1, 0))
    tab = if params["tab"] in tabs, do: params["tab"], else: "general"
    {:noreply, assign(socket, tab: tab)}
  end

  # `loaded` is the file's text, for the conflict check of a save; `saved`
  # is its text as a draft writes it, so an unchanged draft is not dirty.
  defp load_file(socket) do
    socket = assign(socket, base: nil, base_key: nil, base_error: nil, inherit: nil)

    with {:ok, path, text} <- Design.read(),
         {:ok, data} <- Design.decode(text) do
      socket
      |> assign(path: path, loaded: text, saved: Design.encode(data), missing: false)
      |> assign(view: nil)
      |> put_data(data)
    else
      {:error, message} when is_binary(message) ->
        socket
        |> assign(missing: false, path: Design.source_path(), loaded: nil, saved: nil)
        |> assign(data: nil, effective: nil, text: "", names: nil, view: nil, error: message)

      {:error, _} ->
        socket
        |> assign(missing: true, path: nil, loaded: nil, saved: nil)
        |> assign(data: nil, effective: nil, text: "", names: nil, view: nil, error: nil)
    end
  end

  # The draft is the file's own data; a design that extends another shows the
  # effective design (`Pyro.Studio.Design.Inherit`) and edits its own data.
  # The previews of the inputs draw from the last view that built.
  defp put_data(socket, data) do
    socket = socket |> assign(data: data, text: Design.encode(data)) |> put_base(data)
    inherit = socket.assigns.base && Inherit.new(data, socket.assigns.base)
    effective = if inherit, do: inherit.effective, else: data

    # `extends` is relative to the file, so a design that extends another
    # builds from its absolute path.
    source =
      if extends(data), do: socket.assigns.path, else: display_path(socket.assigns.path)

    socket =
      case Design.build(data, source) do
        {:ok, view} -> assign(socket, view: view, error: nil)
        {:error, message} -> assign(socket, error: message)
      end

    names =
      effective
      |> Design.names()
      |> Map.merge(%{view: socket.assigns.view, inherit: inherit})

    assign(socket, inherit: inherit, effective: effective, names: names)
  end

  # The base design is read again only when `extends` changes.
  defp put_base(socket, data) do
    key = {extends(data), socket.assigns.path}

    cond do
      socket.assigns.base_key == key ->
        socket

      extends(data) == nil ->
        assign(socket, base: nil, base_error: nil, base_key: key)

      true ->
        case Inherit.base(data, socket.assigns.path || Design.source_path()) do
          {:ok, base} -> assign(socket, base: base, base_error: nil, base_key: key)
          {:error, message} -> assign(socket, base: nil, base_error: message, base_key: key)
        end
    end
  end

  defp extends(%Jason.OrderedObject{} = data), do: data["extends"]
  defp extends(_data), do: nil

  defp apply_edit(socket, result) do
    case result do
      {:ok, data} -> {:noreply, socket |> assign(notice: nil) |> put_data(data)}
      {:error, reason} -> {:noreply, assign(socket, notice: edit_error(reason))}
    end
  end

  defp edit_error({:invalid_number, text}), do: "Not a number: #{inspect(text)}"
  defp edit_error(:empty_key), do: "Give the new entry a name."
  defp edit_error({:duplicate_key, key}), do: "There is already an entry #{inspect(key)}."

  defp edit_error({:reserved_key, key}),
    do: "#{inspect(key)} cannot name an entry: it documents the scale."

  defp edit_error(:inherited_name),
    do: "The base design has this entry, so its name cannot change here. Add a new entry instead."

  defp edit_error(:inherited_item),
    do: "The base design has this entry, so it cannot be removed here; change its values instead."

  defp edit_error(:inherited_order),
    do: "This list merges with the base design's by name, so it keeps the base's order."

  defp edit_error(reason), do: "Could not change the design: #{inspect(reason)}"

  # An edit of the draft; with a base, the paths are of the effective design.
  defp edit(%{inherit: %Inherit{} = inherit}, fun, args),
    do: apply(Inherit, fun, [inherit | args])

  defp edit(%{data: data}, fun, args), do: apply(Design, fun, [data | args])

  defp dirty?(assigns), do: assigns.text != assigns.saved

  defp problems?(assigns),
    do: assigns.error != nil or (assigns.view != nil and assigns.view.problems != [])

  # A path from the page: a list of keys and indexes.
  defp path(%{"path" => json}) do
    case Jason.decode(json) do
      {:ok, path} when is_list(path) ->
        if Enum.all?(path, &(is_binary(&1) or is_integer(&1))), do: {:ok, path}, else: :error

      _ ->
        :error
    end
  end

  defp path(_params), do: :error

  @impl true
  def handle_event(event, _params, %{assigns: %{data: nil}} = socket)
      when event in ~w(set add remove move reset),
      do: {:noreply, socket}

  def handle_event("set", params, socket) do
    case path(params) do
      {:ok, path} -> apply_edit(socket, edit(socket.assigns, :set, [path, params]))
      :error -> {:noreply, socket}
    end
  end

  def handle_event("add", params, socket) do
    case path(params) do
      {:ok, path} -> apply_edit(socket, edit(socket.assigns, :add, [path, params["key"]]))
      :error -> {:noreply, socket}
    end
  end

  def handle_event("remove", params, socket) do
    case path(params) do
      {:ok, path} -> apply_edit(socket, edit(socket.assigns, :remove, [path]))
      :error -> {:noreply, socket}
    end
  end

  # Removes an override of an inherited value.
  def handle_event("reset", params, %{assigns: %{inherit: %Inherit{} = inherit}} = socket) do
    case path(params) do
      {:ok, path} -> apply_edit(socket, Inherit.reset(inherit, path))
      :error -> {:noreply, socket}
    end
  end

  def handle_event("reset", _params, socket), do: {:noreply, socket}

  def handle_event("move", %{"from" => from, "to" => to} = params, socket)
      when is_integer(from) and is_integer(to) do
    case path(params) do
      {:ok, path} -> apply_edit(socket, edit(socket.assigns, :move, [path, from, to]))
      :error -> {:noreply, socket}
    end
  end

  def handle_event("move", _params, socket), do: {:noreply, socket}

  def handle_event("revert", _params, socket),
    do: {:noreply, socket |> assign(notice: nil) |> load_file()}

  def handle_event("save", _params, socket) do
    %{data: data, loaded: loaded} = socket.assigns

    if problems?(socket.assigns) do
      {:noreply, assign(socket, notice: "Fix the problems before saving.")}
    else
      case Design.save(data, loaded) do
        :ok ->
          text = Design.encode(data)

          {:noreply,
           assign(socket,
             loaded: text,
             saved: text,
             generating: true,
             generated: nil,
             notice: nil
           )}

        {:error, :conflict} ->
          {:noreply,
           assign(socket,
             notice:
               "The file changed on disk since it was loaded, so nothing was written. Revert to load it."
           )}

        {:error, reason} ->
          {:noreply, assign(socket, notice: "Could not save: #{inspect(reason)}")}
      end
    end
  end

  def handle_event("dismiss", _params, socket),
    do: {:noreply, assign(socket, notice: nil, generated: nil)}

  @impl true
  def handle_info({:generated, result, _affected}, socket) do
    socket =
      if socket.assigns.generating,
        do: assign(socket, generating: false, generated: result),
        else: socket

    # A design that changed on disk, while there is no draft, is loaded again.
    case Design.read() do
      {:ok, _path, text} when text != socket.assigns.loaded ->
        if dirty?(socket.assigns), do: {:noreply, socket}, else: {:noreply, load_file(socket)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  defp tabs do
    Enum.map(Schema.sections(), fn {key, label, _spec} -> {key, label} end) ++
      [{"contrast", "Contrast"}, {"source", "Source"}]
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="studio design">
      <nav class="sidebar">
        <header>
          <h1><.link navigate="/" class="home">Pyro Studio</.link></h1>
        </header>
        <h2 class="plans-head">Design</h2>
        <ul class="components" role="tablist" aria-label="Sections of the design">
          <li :for={{key, label} <- tabs()}>
            <.link
              patch={"/design?tab=#{key}"}
              class={["component", @tab == key && "selected"]}
              id={"design-tab-#{key}"}
              role="tab"
              aria-selected={to_string(@tab == key)}
            >
              {label}
            </.link>
          </li>
        </ul>
        <p class="design-nav-links">
          <.link navigate="/plans" class="button-link">Plans</.link>
        </p>
      </nav>

      <main class="main design-main">
        <p :if={@missing} class="empty" id="design-missing">
          No design file at <code>{Design.source_path()}</code>. Set <code>config :pyro_studio, :design_path</code>.
        </p>

        <div :if={!@missing} class="design-bar" id="design-bar">
          <code>{display_path(@path)}</code>
          <span :if={dirty?(assigns)} class="badge" id="design-dirty">unsaved draft</span>
          <span :if={@generating} class="design-status" id="design-generating">
            Regenerating…
          </span>
          <span
            :if={@generated}
            class={["design-status", @generated["status"] != "ok" && "error"]}
            id="design-generated"
          >
            {if @generated["status"] == "ok", do: "Generated.", else: "The generator failed."}
          </span>
          <span class="design-bar-actions">
            <UITheme.toggle mode={@ui_theme} />
            <button
              type="button"
              class="primary"
              id="design-save"
              phx-click="save"
              disabled={not dirty?(assigns) or problems?(assigns)}
            >
              Save
            </button>
            <button
              type="button"
              id="design-revert"
              phx-click="revert"
              disabled={not dirty?(assigns)}
            >
              Revert
            </button>
          </span>
        </div>

        <p :if={@notice} class="modal-error" id="design-notice" role="status">
          {@notice} <button type="button" class="link" phx-click="dismiss">Dismiss</button>
        </p>
        <p :if={@inherit} class="hint design-extends" id="design-extends">
          Extends <code>{@inherit.extends}</code>
          (<code>{display_path(@inherit.from)}</code>). Values marked <em>inherited</em>
          come from it; change one to override it, and <em>Reset</em>
          an override to inherit again.
        </p>
        <pre :if={@base_error} class="modal-error design-error" id="design-base-error">{@base_error}</pre>
        <pre :if={@error} class="modal-error design-error" id="design-error">{@error}</pre>
        <div :if={@view && @view.problems != []} class="modal-error design-error" id="design-problems">
          <p>
            {length(@view.problems)} failed {if length(@view.problems) == 1,
              do: "check",
              else: "checks"}:
          </p>
          <pre :for={problem <- @view.problems}>{problem}</pre>
        </div>

        <div :if={@data} class="design-tab" id={"design-panel-#{@tab}"} role="tabpanel">
          <%= case @tab do %>
            <% "contrast" -> %>
              <.contrast :if={@view} pairs={@view.pairs} />
            <% "source" -> %>
              <p class="hint">
                The design file as JSON. Change it through the inputs of the other tabs.
              </p>
              <div class="design-source" id="design-source">{highlight(@text)}</div>
            <% tab -> %>
              <.section tab={tab} data={@effective} names={@names} />
          <% end %>
        </div>
      </main>
    </div>
    """
  end

  attr :tab, :string, required: true
  attr :data, :any, required: true
  attr :names, :map, required: true

  defp section(assigns) do
    {key, label, spec} = List.keyfind(Schema.sections(), assigns.tab, 0)

    assigns =
      assign(assigns,
        spec: spec,
        label: if(spec.type in [:list, :map], do: label),
        value: if(key == "general", do: assigns.data, else: Schema.get(assigns.data, [key])),
        path: if(key == "general", do: [], else: [key])
      )

    ~H"""
    <DesignForm.field spec={@spec} value={@value} path={@path} names={@names} label={@label} />
    """
  end

  attr :pairs, :list, required: true

  defp contrast(assigns) do
    assigns = assign(assigns, failing: Enum.count(assigns.pairs, &(not &1.ok)))

    ~H"""
    <p id="contrast-summary">
      {if @failing == 0,
        do: "All #{length(@pairs)} pairs meet their minimum.",
        else: "#{@failing} of #{length(@pairs)} pairs fail."} The lowest margins first.
    </p>
    <table class="design-table" id="contrast-pairs">
      <thead>
        <tr>
          <th>Theme</th><th>Mode</th><th>Role</th><th>Text</th><th>Background</th><th>Ratio</th><th>
            Minimum
          </th>
        </tr>
      </thead>
      <tbody>
        <tr :for={p <- @pairs} class={!p.ok && "fail"}>
          <td>{p.theme}</td>
          <td>{if p.mode, do: "#{elem(p.mode, 0)}: #{elem(p.mode, 1)}"}</td>
          <td>{p.role}</td>
          <td>{p.fg}</td>
          <td>{p.bg}</td>
          <td>{ratio(p.ratio)}:1</td>
          <td>{ratio(p.needed)}:1</td>
        </tr>
      </tbody>
    </table>
    """
  end

  # The file highlighted by Lumis; plain escaped text if it cannot be.
  defp highlight(text) do
    case Highlight.html(text, "design.json") do
      {:ok, html} ->
        Phoenix.HTML.raw(html)

      {:error, _} ->
        Phoenix.HTML.raw([
          ~s(<pre class="lumis code"><code>),
          text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string(),
          "</code></pre>"
        ])
    end
  end

  # The path from the workspace root (the parent of the library).
  defp display_path(nil), do: "design.json"

  defp display_path(path) do
    root = Path.expand("..", Application.get_env(:pyro_studio, :library_path, "."))
    Path.relative_to(path, root)
  end

  defp ratio(value), do: :erlang.float_to_binary(value / 1, decimals: 2)
end
