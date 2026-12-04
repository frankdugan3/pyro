defmodule Pyro.Studio.Web.StudioLiveTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Capture
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Generator
  alias Pyro.Studio.Web.StudioLive

  defp result(name) do
    Generator.parse_output(File.read!(Path.join(Fixtures.fixtures_path(), name)))
  end

  test "renders the sidebar and the first component's stories", %{conn: conn} do
    {:ok, view, html} = live(conn, "/")

    assert html =~ "Pyro Studio"
    assert has_element?(view, "#nav-button", "pyro-button")
    assert has_element?(view, "#nav-badge", "pyro-badge")
    assert has_element?(view, "#nav-button.selected")

    assert has_element?(
             view,
             "iframe#frame-button-default-default[src='/preview/button/default/default?target=live_view&v=0']"
           )

    assert has_element?(view, "iframe#frame-button-matrix-action-light-hover")
    assert has_element?(view, "iframe#frame-button-matrix-confirm-dark-rest")
    assert has_element?(view, "#component-description p", "Triggers an action.")
    # The guide is Markdown: one paragraph per block.
    assert has_element?(view, "#component-guide p", "Use for the main action of a form.")
    assert has_element?(view, "#component-guide p", "Do not use for navigation.")
  end

  test "the page loads only the Phoenix and LiveView builds plus the Studio client", %{conn: conn} do
    html = conn |> get("/") |> html_response(200)
    assert html =~ ~s(src="/vendor/phoenix/phoenix.min.js")
    assert html =~ ~s(src="/vendor/phoenix_live_view/phoenix_live_view.min.js")
    assert html =~ ~s(<script type="module" src="/studio/app.js">)
    assert html =~ ~s(href="/studio/studio.css")

    for path <-
          ~w(/vendor/phoenix/phoenix.min.js /vendor/phoenix_live_view/phoenix_live_view.min.js
                   /studio/app.js /studio/studio.css /studio/capture-math.js) do
      assert build_conn() |> get(path) |> response(200), path
    end
  end

  describe "color mode" do
    test "an inline script applies the stored mode before the stylesheet loads", %{conn: conn} do
      html = conn |> get("/") |> html_response(200)
      assert html =~ ~s(<html lang="en" data-studio-theme="system">)

      [head, _] =
        String.split(html, ~s(<link rel="stylesheet" href="/studio/studio.css"), parts: 2)

      assert head =~ "localStorage.getItem(\"pyro-studio:theme\")"
      assert head =~ "setAttribute(\"data-studio-theme\",m)"

      css = build_conn() |> get("/studio/studio.css") |> response(200)
      assert css =~ "color-scheme: light dark"
      assert css =~ ~s(:root[data-studio-theme="dark"] { color-scheme: dark; })
      assert css =~ "light-dark("
    end

    test "the toggle has three modes and follows the stored one", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/")

      for mode <- ~w(system light dark) do
        assert has_element?(view, "#ui-theme-#{mode}")
      end

      assert has_element?(view, "#ui-theme-system[aria-pressed=true]")
      assert has_element?(view, "#ui-theme-dark[aria-pressed=false]")

      view |> element("#ui-theme-dark") |> render_click()
      assert has_element?(view, "#ui-theme-dark[aria-pressed=true]")
      assert has_element?(view, "#ui-theme-system[aria-pressed=false]")
      assert_push_event(view, "studio:ui-theme", %{mode: "dark"})

      conn = Phoenix.LiveViewTest.put_connect_params(build_conn(), %{"ui_theme" => "light"})
      {:ok, view, _html} = live(conn, "/")
      assert has_element?(view, "#ui-theme-light[aria-pressed=true]")

      render_click(view, "ui_theme", %{"mode" => "neon"})
      assert has_element?(view, "#ui-theme-light[aria-pressed=true]")
    end
  end

  test "the preview theme control forces a theme on every preview", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")
    assert has_element?(view, "#preview-theme option[value='']", "Story theme")
    assert has_element?(view, "#preview-theme option[value=dark]")

    view |> element("#preview-theme") |> render_change(%{"theme" => "dark"})

    assert has_element?(
             view,
             "iframe#frame-button-default-default[src='/preview/button/default/default?target=live_view&theme=dark&v=0']"
           )

    view |> element("#preview-theme") |> render_change(%{"theme" => ""})

    assert has_element?(
             view,
             "iframe[src='/preview/button/default/default?target=live_view&v=0']"
           )

    view |> element("#preview-theme") |> render_change(%{"theme" => "nope"})

    assert has_element?(
             view,
             "iframe[src='/preview/button/default/default?target=live_view&v=0']"
           )
  end

  describe "capture" do
    test "every connected view is an agent; the status follows the browser", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/")

      assert has_element?(view, "#capture-agent[phx-hook=CaptureAgent]")
      assert has_element?(view, "#capture-status", "Capture: off")
      assert has_element?(view, "#capture-agent button[data-capture-enable]", "Enable capture")
      assert has_element?(view, "#capture-stage[phx-update=ignore] [data-stage-viewport]")
      assert Enum.any?(Capture.agents(), &(&1.pid == view.pid and &1.status == "off"))

      render_hook(view, "capture_status", %{"status" => "on", "method" => "element", "dpr" => 2})
      assert has_element?(view, "#capture-status", "Capture: on (element crop)")
      assert has_element?(view, "#capture-agent button[data-capture-stop]", "Stop capture")
      refute has_element?(view, "#capture-agent button[data-capture-enable]")

      assert %{status: "on", info: %{"method" => "element", "dpr" => 2}} =
               Enum.find(Capture.agents(), &(&1.pid == view.pid))

      render_hook(view, "capture_status", %{"status" => "ended", "method" => nil})
      assert has_element?(view, "#capture-status", "Capture: track ended")
      assert has_element?(view, "#capture-agent button[data-capture-enable]")

      render_hook(view, "capture_status", %{
        "status" => "off",
        "error" => "Capture was not allowed: NotAllowedError"
      })

      assert has_element?(view, "#capture-error", "Capture was not allowed")
    end

    test "a capture request is pushed to the connected agent and resolved by its upload", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, "/")
      render_hook(view, "capture_status", %{"status" => "on", "method" => "region"})

      task =
        Task.async(fn ->
          Capture.request(:screenshot, %{component: "button", story: "default", cell: "default"})
        end)

      assert_push_event(view, "pyro:capture", %{"id" => id, "token" => token} = request)
      assert request["kind"] == "screenshot"
      assert request["upload"] == "/capture/#{id}"
      assert has_element?(view, "#capture-jobs", "screenshot / button / default / default")

      png = Fixtures.png(8, 8)

      conn =
        build_conn()
        |> put_req_header("content-type", "image/png")
        |> put_req_header("x-pyro-capture-token", token)
        |> post("/capture/#{id}", png)

      assert conn.status == 204
      assert {:ok, %{png: ^png, width: 8}} = Task.await(task)

      render_hook(view, "capture_done", %{"id" => id})
      refute has_element?(view, "#capture-jobs")
    end

    test "closing the view removes the agent", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/")
      pid = view.pid
      assert Enum.any?(Capture.agents(), &(&1.pid == pid))

      ref = Process.monitor(pid)
      GenServer.stop(pid, :normal)
      assert_receive {:DOWN, ^ref, _, _, _}
      refute Enum.any?(Capture.agents(), &(&1.pid == pid))
    end
  end

  test "selects a component from the query", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/?c=badge")
    assert has_element?(view, "#nav-badge.selected")
    assert has_element?(view, "iframe#frame-badge-default-default")
    refute has_element?(view, "iframe#frame-button-default-default")
  end

  test "shows the diagnostics overlay over a broken component and keeps the previews", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, "/")
    # The generator result is global, and other tests change it. Start from a
    # good run, without reloads, so this test does not depend on test order.
    send(view.pid, {:generated, result("gen_ok.json"), MapSet.new()})
    refute has_element?(view, "#diagnostics-overlay")

    send(view.pid, {:generated, result("gen_error.json"), MapSet.new()})

    assert has_element?(view, "#diagnostics-overlay")
    html = render(view)
    assert html =~ "unknown prop :disabld"
    assert html =~ "Did you mean :disabled?"
    assert html =~ "lib/pyro/components/button.ex:12:5"
    assert has_element?(view, "#nav-button .badge.error")
    assert has_element?(view, "#nav-badge .badge.ok")
    # The last good render stays: iframes are not reloaded.
    assert has_element?(
             view,
             "iframe[src='/preview/button/default/default?target=live_view&v=0']"
           )

    view |> element("#diagnostics-overlay button", "Hide") |> render_click()
    refute has_element?(view, "#diagnostics-overlay")
  end

  test "a successful run reloads only the affected iframes", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")

    send(view.pid, {:generated, result("gen_ok.json"), MapSet.new(["pyro-button"])})

    assert has_element?(
             view,
             "iframe[src='/preview/button/default/default?target=live_view&v=1']"
           )

    assert has_element?(view, "#nav-button .badge.ok")

    {:ok, view2, _} = live(build_conn(), "/?c=badge")
    send(view2.pid, {:generated, result("gen_ok.json"), MapSet.new(["pyro-button"])})

    assert has_element?(
             view2,
             "iframe[src='/preview/badge/default/default?target=live_view&v=0']"
           )

    send(view2.pid, {:generated, result("gen_ok.json"), :all})

    assert has_element?(
             view2,
             "iframe[src='/preview/badge/default/default?target=live_view&v=1']"
           )
  end

  test "shows console errors reported by a preview", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")

    render_hook(view, "console_error", %{
      "component" => "button",
      "story" => "default",
      "cell" => "default",
      "message" => "TypeError: boom"
    })

    assert render(view) =~ "TypeError: boom"
  end

  test "diagnostics without a component show in a banner", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")

    send(
      view.pid,
      {:generated, Generator.failure("mix executable not found in PATH", ""), MapSet.new()}
    )

    assert has_element?(view, "#global-diagnostics", "mix executable not found")
  end

  describe "component tabs" do
    test "the preview tab is open by default and lists the code tabs", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/?c=button")

      assert has_element?(view, "#tab-preview[aria-current=page]")
      assert has_element?(view, "#tab-source[href='/?c=button&tab=source']", "Source")
      assert has_element?(view, "#tab-css", "CSS")
      assert has_element?(view, "#tab-live", "LiveView")
      assert has_element?(view, "#tab-solid", "Solid")
      refute has_element?(view, "#code-view")
      assert has_element?(view, "#preview-pane:not([hidden]) iframe#frame-button-default-default")
    end

    test "the source tab shows the component module", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/?c=button")
      view |> element("#tab-source") |> render_click()

      assert_patch(view, "/?c=button&tab=source")
      assert has_element?(view, "#tab-source[aria-current=page]")
      assert has_element?(view, "#code-path", "library/lib/pyro/components/button.ex")
      assert has_element?(view, "#code-contents pre.lumis code.language-elixir")
      assert has_element?(view, "#code-contents .l-line[data-line='1']", "defmodule")

      assert has_element?(
               view,
               "#code-contents .l-line[data-line='1'] .l-keyword-function",
               "defmodule"
             )

      # The previews stay mounted, hidden, so they do not reload.
      assert has_element?(view, "#preview-pane[hidden] iframe#frame-button-default-default")
    end

    test "an adapter tab shows its generated file, and the sidebar keeps the tab", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/?c=button&tab=live")
      assert has_element?(view, "#code-path", "dist/live/lib/pyro/components/live/button.ex")

      {:ok, view, _html} = live(conn, "/?c=button&tab=live&file=live/test/button_test.exs")
      assert has_element?(view, "#code-path", "dist/live/test/button_test.exs")
      assert has_element?(view, "#code-contents .l-comment", "A generated test")
      assert has_element?(view, "#nav-badge[href='/?c=badge&tab=live']")
    end

    test "the page links the highlight stylesheet, which follows the color mode", %{conn: conn} do
      assert conn |> get("/") |> html_response(200) =~ ~s(href="/highlight.css")

      conn = build_conn() |> get("/highlight.css")
      assert response_content_type(conn, :css)
      css = response(conn, 200)
      assert css =~ ~r/\.l-keyword \{\n  color: light-dark\(#[0-9a-f]+, #[0-9a-f]+\);/
      assert css =~ "background-color: var(--panel);"
      assert css =~ "@layer lumis {"
    end

    test "an unknown tab, or one the component lacks, shows the preview", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/?c=button&tab=nope")
      assert has_element?(view, "#tab-preview[aria-current=page]")
      refute has_element?(view, "#code-view")
    end

    test "a file outside the tab falls back to its first file", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/?c=button&tab=source&file=../../mix.exs")
      assert has_element?(view, "#code-path", "lib/pyro/components/button.ex")
    end
  end

  test "affected_tags/3 adds components whose stories changed" do
    old = %{"components" => [%{"tag" => "a", "x" => 1}, %{"tag" => "b"}]}
    new = %{"components" => [%{"tag" => "a", "x" => 2}, %{"tag" => "b"}]}
    assert StudioLive.affected_tags(old, new, MapSet.new()) == ["a"]
    assert StudioLive.affected_tags(old, new, :all) == ["a", "b"]
  end
end
