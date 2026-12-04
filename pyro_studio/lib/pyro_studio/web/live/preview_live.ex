defmodule Pyro.Studio.Web.PreviewLive do
  @moduledoc """
  A LiveView that renders one story cell with the generated LiveView
  components, so their hooks run in the preview (`PreviewLayout` connects
  the LiveSocket).

  A component event (a hook's `pushEvent`, a `JS.push`) arrives as the
  event that the cell's `handles` named; it is sent back to the page as
  `pyro:emitted`, and a controlled story's `controls` apply it to a prop
  (`handles select: {:selected, :id}` sets `selected` to the detail's
  `id`) or drop a slot entry (`handles remove: {:drop, :attachment, :id}`
  drops the entry whose `value` is the detail's `id`), so the cell renders
  again, as the caller of the component would. `pyro:set_props` (a
  behavior spec's `set_props`) merges new props into the cell.

  With `"upload" => true` in the session (`?upload=1` on the preview), each
  upload prop of the component (`live_view: :upload`) gets an upload of
  its name (`allow_upload/3`, with the cell's `accept` and `multiple`, and
  `auto_upload`), which the cell receives as `@uploads.<name>`; the cell
  sits in a form with `phx-change`, as a live file input needs. A finished
  entry is consumed and sent to the page as `pyro:emitted` with the type
  `upload` and `%{upload, name, size}`. Without it, the cell renders as
  in the Solid target, which has no upload.
  """

  use Phoenix.LiveView

  alias Pyro.Studio.{Library, LiveTarget}

  @impl true
  def mount(_params, %{"component" => name, "cell" => cell} = session, socket) do
    if cell["locale"], do: Gettext.put_locale(cell["locale"])
    stories = Library.stories()
    component = Library.component(stories, name)

    socket =
      socket
      |> assign(stories: stories, component: component, cell: cell)
      |> allow_uploads(if(session["upload"] == true, do: upload_props(component), else: []))
      |> compile()

    # The cell's locale and zone, as the page's on_mount puts them.
    LiveTarget.put_locale(stories, cell)

    # The page reports the cell rendered once the socket mounted it.
    socket = if connected?(socket), do: push_event(socket, "pyro:mounted", %{}), else: socket
    {:ok, socket, layout: false}
  end

  @impl true
  def render(%{module: module, upload_names: []}) when module != nil, do: module.render(%{})

  def render(%{module: module} = assigns) when module != nil do
    ~H"""
    <form id="pyro-upload-form" phx-change="pyro:upload_change" phx-submit="pyro:upload_change">
      {@module.render(%{uploads: @uploads})}
    </form>
    """
  end

  def render(assigns) do
    ~H"""
    <pre data-pyro-preview-error style="color:#b91c1c;white-space:pre-wrap">{@error}</pre>
    """
  end

  @doc "The names of the upload props (`live_view: :upload`) of a component from `stories.json`."
  def upload_props(nil), do: []

  def upload_props(component) do
    for %{"name" => name, "type" => "upload"} <- component["props"] || [],
        Regex.match?(~r/^[a-z][a-z0-9_]*$/, name),
        do: name
  end

  defp allow_uploads(socket, names) do
    props = socket.assigns.cell["props"] || %{}

    accept =
      case props["accept"] do
        accept when is_binary(accept) and accept != "" ->
          accept |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

        _ ->
          :any
      end

    socket = assign(socket, :upload_names, names)

    Enum.reduce(names, socket, fn name, socket ->
      allow_upload(socket, String.to_atom(name),
        accept: accept,
        max_entries: if(props["multiple"] == true, do: 10, else: 1),
        auto_upload: true,
        progress: &uploaded/3
      )
    end)
  end

  # A finished entry is consumed (the preview keeps no file) and reported.
  defp uploaded(upload, %{done?: true} = entry, socket) do
    size =
      consume_uploaded_entry(socket, entry, fn %{path: path} -> {:ok, File.stat!(path).size} end)

    {:noreply,
     push_event(socket, "pyro:emitted", %{
       type: "upload",
       detail: %{upload: upload, name: entry.client_name, size: size}
     })}
  end

  defp uploaded(_upload, _entry, socket), do: {:noreply, socket}

  # A behavior spec's `set_props` (`window.__pyroSetProps` in
  # `PreviewLayout`): the caller renders the cell again with these props.
  @impl true
  def handle_event("pyro:set_props", %{"props" => props}, socket) when is_map(props) do
    cell = socket.assigns.cell
    cell = Map.put(cell, "props", Map.merge(cell["props"] || %{}, props))
    {:noreply, socket |> assign(:cell, cell) |> compile()}
  end

  # The form around a cell with an upload: LiveView validates the entries.
  def handle_event("pyro:upload_change", _params, socket), do: {:noreply, socket}

  def handle_event(event, params, socket) do
    socket = push_event(socket, "pyro:emitted", %{type: event, detail: params})

    case (socket.assigns.cell["controls"] || %{})[event] do
      [prop, key] ->
        props = Map.put(socket.assigns.cell["props"] || %{}, prop, params[key])
        cell = Map.put(socket.assigns.cell, "props", props)
        {:noreply, socket |> assign(:cell, cell) |> compile()}

      # `handles remove: {:drop, :attachment, :id}`: the caller removes the
      # slot entry whose `value` is the detail's `id`.
      %{"drop" => slot, "key" => key} ->
        slots = socket.assigns.cell["slots"] || %{}
        value = params[key]

        entries =
          slots
          |> Map.get(slot, [])
          |> List.wrap()
          |> Enum.reject(&match?(%{"props" => %{"value" => ^value}}, &1))

        cell = Map.put(socket.assigns.cell, "slots", Map.put(slots, slot, entries))
        {:noreply, socket |> assign(:cell, cell) |> compile()}

      _ ->
        {:noreply, socket}
    end
  end

  defp compile(socket) do
    %{stories: stories, component: component, cell: cell, upload_names: uploads} = socket.assigns

    case LiveTarget.module(stories, component, cell, Pyro.Studio.dist_path(), uploads) do
      {:ok, module} -> assign(socket, module: module, error: nil)
      {:error, message} -> assign(socket, module: nil, error: message)
    end
  end
end
