defmodule Pyro.Studio.Web.PreviewController do
  @moduledoc """
  Serves one story cell, in one target, as a bare HTML page.

  `?target=live_view` (the default) renders the cell on the server with the
  generated LiveView function components (`Pyro.Studio.LiveTarget`), as
  LiveView sends it. `?target=solid` gives the cell to the generated Solid
  components, which render it in the page (`Pyro.Studio.SolidTarget` builds
  the bundle, served at `/preview-assets/solid.js`). `?theme=dark` overrides
  the theme, and `?density=compact` (any mode of the design, by its name)
  forces a mode value with its attribute on `<html>`. `?upload=1` gives a
  LiveView cell's upload props a LiveView upload (`PreviewLive`).

  The page links `/dist/css/tokens.css` and loads two Studio scripts:
  `/studio/preview.js` reports console errors, and the module
  `/studio/preview-client.js` adds `components.css` and `icons.css` with
  the forced-state transform, waits until the cell is rendered and answers
  the capture stage (readiness, forced states, crop rectangles, snapshots
  and audits) by `postMessage`. Both targets use the same stylesheets, so
  their pages must look the same.
  """

  use Pyro.Studio.Web, :controller

  alias Pyro.IR.Names
  alias Pyro.Studio.{Library, LiveTarget, SolidTarget}

  @targets ~w(live_view solid)

  @doc "The targets that a preview can show."
  def targets, do: @targets

  def show(conn, %{"component" => component, "story" => story, "cell" => cell} = params) do
    stories = Library.stories()
    target = if params["target"] in @targets, do: params["target"], else: "live_view"

    case lookup(stories, component, story, cell) do
      {:ok, c, s, cell} when target == "live_view" ->
        theme = params["theme"] || cell["theme"] || stories["default_theme"]

        # A small LiveView with a LiveSocket, so the components' hooks run.
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_root_layout(html: {Pyro.Studio.Web.PreviewLayout, :root})
        |> put_layout(false)
        |> assign(:shell, shell(stories, c, s, cell, theme, target, params))
        |> Phoenix.LiveView.Controller.live_render(Pyro.Studio.Web.PreviewLive,
          session: %{
            "component" => c["name"],
            "cell" => cell,
            "upload" => params["upload"] in ["1", "true"]
          }
        )

      {:ok, c, s, cell} ->
        theme = params["theme"] || cell["theme"] || stories["default_theme"]

        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/html")
        |> send_resp(200, page(stories, c, s, cell, theme, target, params))

      {:error, {:not_found, what}} ->
        conn
        |> put_resp_content_type("text/plain")
        |> send_resp(404, "#{what} not found")
    end
  end

  @doc """
  A story cell, or (story `"_expect"`, cell `"<index>"`, as in
  `/preview/:component/_expect/:index`) the input of an expectation of the
  component's `conformance` section. Returns `{:ok, component, story, cell}`
  or `{:error, {:not_found, what}}`.
  """
  def lookup(stories, component, "_expect", index) do
    with %{} = c <- Library.component(stories, component),
         {i, ""} <- Integer.parse(index),
         %{} = x <- Enum.at(c["expectations"] || [], i) do
      cell = %{
        "id" => index,
        "label" => x["name"],
        "props" => x["props"],
        "slots" => x["slots"],
        "handles" => x["handles"] || [],
        "state" => "rest"
      }

      {:ok, c, %{"name" => "_expect"}, cell}
    else
      _ -> {:error, {:not_found, :expectation}}
    end
  end

  def lookup(stories, component, story, cell), do: Library.lookup(stories, component, story, cell)

  @doc "The bundle of the LiveView components' colocated hooks (`Pyro.Studio.LiveHooks`)."
  def live_hooks(conn, _params) do
    case Pyro.Studio.LiveHooks.bundle() do
      {:ok, path} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/javascript")
        |> send_file(200, path)

      {:error, message} ->
        conn
        |> put_resp_content_type("text/javascript")
        |> send_resp(
          200,
          "console.error(#{Jason.encode!(message)}); window.__pyroLiveHooks = {};"
        )
    end
  end

  @doc "The Solid preview bundle."
  def solid(conn, _params) do
    case SolidTarget.bundle() do
      {:ok, path} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/javascript")
        |> send_file(200, path)

      {:error, message} ->
        conn
        |> put_resp_content_type("text/javascript")
        |> send_resp(
          200,
          "console.error(#{Jason.encode!(message)}); window.__pyroRendered?.(#{Jason.encode!(message)});"
        )
    end
  end

  @doc "Renders the preview page of a cell in a target."
  def page(stories, component, story, cell, theme, target, modes \\ %{}) do
    %{attrs: attrs, head: head} = shell(stories, component, story, cell, theme, target, modes)
    attrs = Enum.map_join(attrs, fn {k, v} -> ~s( #{k}="#{escape(v)}") end)
    {body, scripts} = body(stories, component, cell, target)

    """
    <!doctype html>
    <html lang="en"#{attrs}>
    <head>
    #{head}</head>
    <body>
    <div id="pyro-preview">#{body}</div>
    #{scripts}</body>
    </html>
    """
  end

  @doc """
  The page's shell, the same in every target: the attributes of `<html>`
  (`[{name, value}]`) and the content of `<head>`.
  """
  def shell(stories, component, story, cell, theme, target, modes \\ %{}) do
    prefix = stories["prefix"] || "pyro"

    attrs =
      [
        {"dir", cell["dir"]},
        {"data-pyro-theme", theme},
        {"data-pyro-prefix", prefix},
        {"data-pyro-component", component["name"]},
        {"data-pyro-tag", component["tag"]},
        {"data-pyro-story", story["name"]},
        {"data-pyro-cell", cell["id"]},
        {"data-pyro-state", cell["state"]},
        {"data-pyro-target", target}
      ]
      |> Kernel.++(Library.mode_attributes(stories, modes))
      |> Kernel.++([{"data-pyro-modes", modes_json(stories, modes)}])
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)

    head = """
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>#{escape(component["name"])} / #{escape(story["name"])} / #{escape(cell["label"] || cell["id"])} (#{target})</title>
    <link rel="stylesheet" href="/dist/css/tokens.css">
    <style>html,body{margin:0}html{background:var(--#{prefix}-color-neutral-surface, Canvas);color:var(--#{prefix}-color-neutral-contrast, CanvasText)}#pyro-preview{display:inline-block;padding:16px;min-width:0}</style>
    <script>window.__pyroRenderedPromise = new Promise((resolve) => { window.__pyroRendered = (error) => resolve(error || null); });</script>
    <script src="/studio/preview.js"></script>
    <script type="module" src="/studio/preview-client.js"></script>
    """

    %{attrs: attrs, head: head}
  end

  # The forced modes as JSON for the annotate UI, or nil (no attribute).
  defp modes_json(stories, modes) do
    case Library.valid_modes(stories, modes) do
      empty when empty == %{} -> nil
      valid -> Jason.encode!(valid)
    end
  end

  defp body(stories, component, cell, "live_view") do
    case LiveTarget.render(stories, component, cell) do
      {:ok, html} ->
        {html, "<script>window.__pyroRendered();</script>\n"}

      {:error, message} ->
        {error(message), "<script>window.__pyroRendered(#{Jason.encode!(message)});</script>\n"}
    end
  end

  defp body(stories, component, cell, "solid") do
    case solid_data(stories, component, cell) do
      {:ok, data} ->
        json = Jason.encode!(data, escape: :html_safe)

        {"",
         ~s(<script type="application/json" id="pyro-cell">#{json}</script>\n) <>
           ~s(<script type="module" src="/preview-assets/solid.js"></script>\n)}

      {:error, message} ->
        {error(message), "<script>window.__pyroRendered(#{Jason.encode!(message)});</script>\n"}
    end
  end

  @doc """
  The data that the Solid preview renders a cell from (`priv/solid/preview.ts`
  reads it from `#pyro-cell`): `solid_cell/4`, with the handlers that the
  cell pretends to have, its controls, its locale and its frame (the
  element around the component, such as `"ul"`). Returns `{:ok, data}`
  or `{:error, message}`.
  """
  def solid_data(stories, component, cell) do
    with {:ok, data} <-
           solid_cell(stories, component, cell["props"] || %{}, cell["slots"] || %{}) do
      {:ok,
       Map.merge(data, %{
         # Each handler records its calls; a control applies the event to
         # a prop, as a controlled component's caller does.
         "handles" => Enum.map(cell["handles"] || [], &handler/1),
         "controls" =>
           Map.new(cell["controls"] || %{}, fn
             {e, [p, k]} ->
               {e, [Names.camel(p), Names.camel(k)]}

             # A dropped slot entry: the slot by its Solid name.
             {e, %{"drop" => s, "key" => k}} ->
               {e, %{"drop" => solid_slot(component, s), "key" => Names.camel(k)}}
           end),
         # The page's locale and zone (`LocaleProvider`): the story's, else
         # the library's default locale and UTC, not the browser's.
         "locale" => cell["locale"] || stories["default_locale"],
         "time_zone" => cell["time_zone"] || "UTC",
         # The element around the component (`"ul"`), as in LiveView.
         "frame" => if(cell["frame"] in Pyro.IR.Story.frames(), do: cell["frame"])
       })}
    end
  end

  # A handled event: its Solid prop (`onRun`) and its name.
  defp handler(event), do: %{"prop" => "on" <> Macro.camelize(event), "event" => event}

  @doc "A cell in the shape of the Solid preview: camelCase props, `children`, Solid component names."
  def solid_cell(stories, component, props, slots) do
    case component["targets"]["solid"] do
      %{"component" => name} ->
        {:ok,
         %{
           "component" => name,
           "props" => Map.new(props, fn {k, v} -> {Names.camel(k), camel_keys(v)} end),
           "slots" =>
             Map.new(slots, fn {k, v} -> {solid_slot(component, k), solid_content(stories, v)} end)
         }}

      _ ->
        {:error, "#{component["name"]} has no Solid output"}
    end
  end

  # A slot's prop in Solid: `children` for the default slot and a family's
  # members.
  defp solid_slot(component, slot) do
    if slot == "inner_block" or slot in (component["member_slots"] || []),
      do: "children",
      else: Names.camel(slot)
  end

  # A slot with an argument (`{"let": content}`) and a value read from it
  # (`{"arg": path}`) keep their shape, with camelCase fields.
  defp solid_content(stories, %{"let" => content}),
    do: %{"let" => solid_content(stories, content)}

  defp solid_content(stories, list) when is_list(list) do
    Enum.flat_map(list, fn
      text when is_binary(text) ->
        [text]

      %{"arg" => path} ->
        [%{"arg" => Enum.map(path, &Names.camel/1)}]

      # An entry of a slot with entries: camelCase attributes.
      %{"attrs" => attrs, "content" => content} ->
        [%{"attrs" => camel_keys(attrs), "content" => solid_content(stories, content)}]

      %{"component" => name} = child ->
        with %{} = c <- Library.component(stories, name),
             {:ok, data} <- solid_cell(stories, c, child["props"] || %{}, child["slots"] || %{}) do
          # The child's handled events: handlers that record their calls.
          case child["handles"] || [] do
            [] -> [data]
            handles -> [Map.put(data, "handles", Enum.map(handles, &handler/1))]
          end
        else
          _ -> []
        end
    end)
  end

  defp solid_content(_stories, content), do: content

  defp camel_keys(%{"arg" => path}) when is_list(path),
    do: %{"arg" => Enum.map(path, &Names.camel/1)}

  defp camel_keys(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {Names.camel(k), camel_keys(v)} end)

  defp camel_keys(list) when is_list(list), do: Enum.map(list, &camel_keys/1)
  defp camel_keys(value), do: value

  defp error(message),
    do:
      ~s(<pre data-pyro-preview-error style="color:#b91c1c;white-space:pre-wrap">#{escape(message)}</pre>)

  defp escape(value),
    do: value |> to_string() |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
