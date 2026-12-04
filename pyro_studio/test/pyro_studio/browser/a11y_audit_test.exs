defmodule Pyro.Studio.Browser.A11yAuditTest do
  # The browser side of the a11y_audit tool: a real preview page in headless
  # Chromium gets a `pyro:a11y` message, loads axe-core from
  # /vendor/axe-core/axe.min.js and answers with the compact audit. The page
  # is the top window here, so it is its own parent and gets the reply.
  # The first run fetches axe-core with `Pyro.NPM`.
  use ExUnit.Case, async: false

  alias Pyro.Studio.Axe
  alias Pyro.Studio.Browser

  @moduletag :browser
  @moduletag timeout: 120_000

  @dist Path.expand("../../../../dist", __DIR__)
  @cell "/preview/button/default/default--variant-solid--intent-neutral--light?target=live_view"

  setup_all do
    previous = Application.get_all_env(:pyro_studio)
    Application.put_env(:pyro_studio, :dist_path, @dist)
    Application.put_env(:pyro_studio, :axe_dir, Pyro.NPM.dir("axe-core"))
    Application.put_env(:pyro_studio, :axe_install, true)
    {:ok, _} = Axe.ensure()
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)

      for key <- [:dist_path, :axe_dir, :axe_install],
          do: Application.put_env(:pyro_studio, key, previous[key])
    end)

    %{chromium: browser}
  end

  defp audit(frame, before \\ "") do
    Browser.eval!(frame, """
    new Promise((resolve) => {
      #{before}
      addEventListener("message", (e) => {
        if (e.data && e.data.type === "pyro:a11y-result" && e.data.id === "t1") resolve(e.data);
      });
      postMessage({ type: "pyro:a11y", id: "t1", script: #{Jason.encode!(Axe.url())}, theme: "light" }, location.origin);
    })
    """)
  end

  defp page(browser) do
    browser
    |> Browser.new_page!()
    |> Browser.goto!(@cell)
    |> Browser.wait_for!("document.documentElement.hasAttribute('data-pyro-ready')")
  end

  test "loads axe-core only for the audit and returns the compact results", %{chromium: browser} do
    frame = page(browser)
    assert Browser.eval!(frame, "typeof window.axe") == "undefined"

    reply = audit(frame)
    refute reply["error"]

    assert %{"axe_version" => "4.14.0", "counts" => %{"passes" => passes}, "violations" => []} =
             reply["audit"]

    assert passes > 0
    assert Browser.eval!(frame, "typeof window.axe") == "object"
  end

  test "audits the cell root and reports the failing node", %{chromium: browser} do
    frame = page(browser)

    reply =
      audit(
        frame,
        ~s|document.getElementById("pyro-preview").insertAdjacentHTML("beforeend", "<img src='x.png'>");|
      )

    assert %{"violations" => violations} = reply["audit"]

    assert %{"impact" => "critical", "helpUrl" => url, "nodes" => [node]} =
             Enum.find(violations, &(&1["id"] == "image-alt"))

    assert url =~ "image-alt"
    assert node["html"] =~ "<img"
    assert node["failureSummary"] =~ "Fix"
    refute Enum.any?(violations, &(&1["id"] == "region"))
  end
end
