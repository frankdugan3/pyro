defmodule Pyro.Studio.Web.PreviewControllerTest do
  use Pyro.Studio.ConnCase, async: true

  alias Pyro.Studio.Web.PreviewController

  test "renders a cell with the LiveView output, in a LiveView that runs the hooks", %{conn: conn} do
    conn = get(conn, "/preview/button/default/default")
    html = response(conn, 200)

    assert html =~ ~s(<html lang="en" data-pyro-theme="light" data-pyro-prefix="pyro")
    assert html =~ ~s(data-pyro-target="live_view")
    assert html =~ ~s(<link rel="stylesheet" href="/dist/css/tokens.css">)
    assert html =~ ~s(<script src="/studio/preview.js"></script>)
    assert html =~ ~s(<script type="module" src="/studio/preview-client.js"></script>)
    assert html =~ ~s(class="pyro-button )
    assert html =~ "Save</button>"
    assert html =~ "data-phx-session"
    assert html =~ ~s(<script src="/preview-assets/live-hooks.js">)
    assert html =~ "new window.LiveView.LiveSocket"
    assert get_resp_header(conn, "cache-control") == ["no-store"]
  end

  test "renders a Solid cell as JSON for the bundle", %{conn: conn} do
    html = conn |> get("/preview/button/default/default?target=solid") |> response(200)
    assert html =~ ~s(data-pyro-target="solid")
    assert html =~ ~s(<div id="pyro-preview"></div>)
    assert html =~ ~s(<script type="application/json" id="pyro-cell">)
    assert html =~ ~s("component":"Button")
    assert html =~ ~s("children":"Save")
    assert html =~ ~s(<script type="module" src="/preview-assets/solid.js"></script>)
  end

  test "uses the cell theme, and the props and slots of the cell", %{conn: conn} do
    html = conn |> get("/preview/pyro-button/matrix/confirm-dark-rest") |> response(200)
    assert html =~ ~s(data-pyro-theme="dark")
    assert html =~ ~s(data-intent="confirm")
    assert html =~ ~s(data-pyro-tag="pyro-button")
  end

  test "renders an expectation of the conformance section", %{conn: conn} do
    html = conn |> get("/preview/button/_expect/0") |> response(200)
    assert html =~ "Plain</button>"
    assert conn |> recycle() |> get("/preview/button/_expect/9") |> response(404) =~ "expectation"
  end

  test "a story's frame wraps the component in both targets" do
    stories = Pyro.Studio.Library.stories()
    {:ok, c, s, cell} = PreviewController.lookup(stories, "button", "default", "default")
    framed = Map.put(cell, "frame", "ul")

    html = PreviewController.page(stories, c, s, framed, "light", "live_view")

    assert html =~
             ~r{<div id="pyro-preview"><ul><button[^>]*class="pyro-button .*</button></ul></div>}s

    assert {:ok, %{"frame" => "ul"}} = PreviewController.solid_data(stories, c, framed)

    # Only the frames of the DSL: another value is no frame.
    assert {:ok, %{"frame" => nil}} =
             PreviewController.solid_data(stories, c, Map.put(cell, "frame", "script"))

    html =
      PreviewController.page(
        stories,
        c,
        s,
        Map.put(cell, "frame", "script"),
        "light",
        "live_view"
      )

    assert html =~ ~r{<div id="pyro-preview"><button}
  end

  test "the query can override the theme", %{conn: conn} do
    html = conn |> get("/preview/button/default/default?theme=dark&v=3") |> response(200)
    assert html =~ ~s(data-pyro-theme="dark")
  end

  test "a component without LiveView output shows the error on the page", %{conn: conn} do
    html = conn |> get("/preview/badge/default/default") |> response(200)
    assert html =~ "data-pyro-preview-error"
  end

  test "unknown cells are 404", %{conn: conn} do
    assert conn |> get("/preview/button/default/nope") |> response(404) =~ "cell not found"
    assert build_conn() |> get("/preview/nope/default/default") |> response(404) =~ "component"
  end

  test "serves the dist root without caching", %{conn: conn} do
    conn = get(conn, "/dist/stories.json")
    assert response(conn, 200) =~ "pyro-button"
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert build_conn() |> get("/dist/css/components.css") |> response(200) =~ "@scope"
  end

  test "serves the preview scripts", %{conn: conn} do
    assert conn |> get("/studio/preview.js") |> response(200) =~ "pyro:console-error"

    client = build_conn() |> get("/studio/preview-client.js") |> response(200)
    assert client =~ "/dist/css/components.css"
    assert client =~ "__pyroRenderedPromise"
    assert client =~ "forceStates"

    assert build_conn() |> get("/studio/force-states.js") |> response(200) =~ "forceStates"
  end
end
