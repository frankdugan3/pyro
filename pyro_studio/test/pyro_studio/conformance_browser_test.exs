defmodule Pyro.Studio.ConformanceBrowserTest do
  # The browser checks of the conformance plan (`plans/dsl.md` 4.1): every
  # story cell and every expectation of the library in `dist/`, opened in
  # headless Chromium in each target (LiveView and Solid), in light and
  # dark (or the cell's own theme, for a matrix cell):
  #
  #   * the preview renders, and nothing logs an error or a warning
  #     (Solid's dev diagnostics too), in every target;
  #   * the two pages' trees, after their effects and controllers ran, are
  #     equal (`normalize` of pyro's checker), so an effect in one target
  #     that changes the tree fails; conformance_test.exs compares the
  #     server renders, before any effect;
  #   * axe-core reports no violation. It runs on the LiveView page only.
  #
  # The checks and the tree parity need no browser: they are in
  # conformance_test.exs. The pixel comparison of the targets is in
  # conformance_pixels_test.exs, which runs on request (`mix test.pixels`).
  #
  # The pages open several at a time (`Pyro.Studio.Conformance.concurrency/0`).
  use ExUnit.Case, async: false

  alias Pyro.Studio.{Axe, Browser, Conformance, Library}

  @moduletag :browser
  @moduletag timeout: 900_000

  @dist Path.expand("../../../dist", __DIR__)
  @checks_path Path.join(:code.priv_dir(:pyro), "conformance/checks.js")
  @external_resource @checks_path

  setup_all do
    previous = Application.get_all_env(:pyro_studio)
    Application.put_env(:pyro_studio, :dist_path, @dist)
    Application.put_env(:pyro_studio, :axe_dir, Pyro.NPM.dir("axe-core"))
    Application.put_env(:pyro_studio, :axe_install, true)
    {:ok, _} = Axe.ensure()
    stories = Library.stories(@dist)
    :ok = Conformance.warm_up!(stories)
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)

      for key <- [:dist_path, :axe_dir, :axe_install],
          do: Application.put_env(:pyro_studio, key, previous[key])
    end)

    %{chromium: browser, stories: stories}
  end

  test "every story and expectation renders in every target, logs nothing, and passes axe",
       ctx do
    cases = Conformance.cases(ctx.stories)

    assert cases != [],
           "no stories in #{@dist}/stories.json; run `mix pyro.gen` in pyro_components"

    visits =
      for(kase <- cases, target <- Conformance.targets(), do: {kase, target})
      |> Conformance.concurrently(fn {kase, target} -> visit(ctx.chromium, kase, target) end)

    failures = Enum.flat_map(visits, fn {failures, _tree} -> failures end)

    # The pages' trees after their effects ran: Solid's is LiveView's.
    drift =
      for [{_, lv}, {_, solid}] <- Enum.chunk_every(visits, 2),
          {kase, lv_tree} = lv,
          {_kase, solid_tree} = solid,
          lv_tree != nil and solid_tree != nil and lv_tree != solid_tree,
          do:
            "#{kase.title}: the pages' trees differ after their effects ran, first at #{first_difference(lv_tree, solid_tree, "root")}"

    assert failures ++ drift == [], Enum.join(failures ++ drift, "\n")
  end

  # Where two normalized trees first differ, and how.
  defp first_difference(%{"tag" => t} = a, %{"tag" => t} = b, path) do
    path = "#{path} > #{t}"

    if a["attrs"] != b["attrs"] do
      "#{path}: LiveView #{Jason.encode!(a["attrs"])}, Solid #{Jason.encode!(b["attrs"])}"
    else
      ca = a["children"] || []
      cb = b["children"] || []

      case Enum.find(Enum.zip(ca, cb), fn {x, y} -> x != y end) do
        {x, y} -> first_difference(x, y, path)
        nil -> "#{path}: LiveView has #{length(ca)} children, Solid #{length(cb)}"
      end
    end
  end

  defp first_difference(a, b, path),
    do: "#{path}: LiveView #{Jason.encode!(a)}, Solid #{Jason.encode!(b)}"

  # Returns `{failures, {kase, tree}}`.
  defp visit(browser, kase, target) do
    name = Conformance.target_name(target)

    result =
      Conformance.visit(browser, kase, target, fn _page, frame ->
        violations = if target == "live_view", do: axe(frame), else: []
        {violations, Conformance.console(frame), tree(frame, kase.component["tag"])}
      end)

    case result do
      {:error, e} ->
        {["#{kase.title}: the #{name} preview failed: #{e}"], {kase, nil}}

      {:ok, {violations, console, tree}} ->
        {for(v <- violations, do: "#{kase.title}: #{name} axe: #{inspect(v)}") ++
           for(item <- console, do: "#{kase.title}: #{name} console: #{inspect(item)}"),
         {kase, tree}}
    end
  end

  # `normalize` of pyro's checker, on the component as the Node render
  # finds it: the element with its class, or the first in the preview.
  defp tree(frame, tag) do
    source = @checks_path |> File.read!() |> String.replace("export function", "function")

    Browser.eval!(frame, """
    (() => {
      #{source}
      const preview = document.getElementById("pyro-preview");
      const host = preview.querySelector(#{Jason.encode!("." <> tag)}) || preview.firstElementChild;
      if (!host) return null;
      // Studio's annotation layer moves into an open modal dialog (the top
      // layer) once it loads: it is not the component's. It leaves while
      // the tree is read, and comes back.
      const away = Array.from(host.querySelectorAll("[data-pyro-studio-annotate]"), (el) => [el, el.parentNode, el.nextSibling]);
      away.forEach(([el]) => el.remove());
      const tree = normalize(host);
      away.forEach(([el, parent, next]) => parent.insertBefore(el, next));
      return tree;
    })()
    """)
  end

  defp axe(frame) do
    Browser.eval!(frame, """
    (async () => {
      await new Promise((resolve) => {
        const s = document.createElement("script");
        s.src = #{Jason.encode!(Axe.url())};
        s.onload = resolve;
        document.head.append(s);
      });
      // An entrance animation (a dialog that fades in as it opens) may still
      // run: axe measured the contrast of its text half-transparent, and
      // failed on a slow run. It audits the end state. An endless animation
      // (a spinner) does not change the contrast.
      await Promise.all(
        document
          .getAnimations()
          .filter((a) => a.effect && a.effect.getComputedTiming().endTime !== Infinity)
          .map((a) => a.finished.catch(() => null))
      );
      // The preview is not a page: `region` (content outside a landmark) is
      // the page's, as in Studio's own audit.
      const audit = await window.axe.run(document.getElementById("pyro-preview"), { resultTypes: ["violations"], rules: { region: { enabled: false } } });
      return audit.violations.map((v) => `${v.id}: ${v.help}`);
    })()
    """)
  end
end
