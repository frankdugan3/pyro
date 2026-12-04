defmodule Pyro.Studio.ConformanceTest do
  # The checks of the conformance plan (`plans/dsl.md` 6) that need no
  # browser, for every story cell and every expectation of the library in
  # `dist/`, once each (the theme changes none of them):
  #
  #   * the checks of its expectations hold in every target
  #     (`pyro/priv/conformance/checks.js`);
  #   * the targets render the same normalized tree (parity);
  #   * Solid logs no error or warning while it renders.
  #
  # The LiveView HTML is the cell as `PreviewLive` renders it; the Solid
  # HTML comes from Solid's server build in Node. Both are parsed in
  # happy-dom (`Pyro.Studio.Conformance`). The Solid package's helpers run
  # their examples here too.
  #
  # What needs a browser is in conformance_browser_test.exs (every page
  # renders, logs nothing and passes axe) and conformance_pixels_test.exs
  # (the targets' screenshots are identical; `mix test --include pixels`).
  use ExUnit.Case, async: false

  alias Pyro.Studio.{Conformance, Library}

  @moduletag timeout: 300_000

  @dist Path.expand("../../../dist", __DIR__)

  setup_all do
    previous = Application.get_env(:pyro_studio, :dist_path)
    Application.put_env(:pyro_studio, :dist_path, @dist)
    on_exit(fn -> Application.put_env(:pyro_studio, :dist_path, previous) end)

    stories = Library.stories(@dist)
    {cells, results, helper_results} = Conformance.node_results(stories)
    %{stories: stories, cells: cells, results: results, helper_results: helper_results}
  end

  test "every story and expectation holds its checks, and renders the same tree, in every target",
       ctx do
    assert ctx.cells != [],
           "no stories in #{@dist}/stories.json; run `mix pyro.gen` in pyro_components"

    failures =
      ctx.cells
      |> Enum.with_index()
      |> Enum.flat_map(fn {cell, i} -> compare(cell.title, ctx.results["#{i}"]) end)

    assert failures == [], Enum.join(failures, "\n")
  end

  test "the helpers of the Solid package give the results of their examples", ctx do
    helpers = Conformance.helpers(ctx.stories)
    assert helpers != [], "no component in #{@dist}/stories.json has helper examples"

    failures =
      for {h, got} <- Enum.zip(helpers, ctx.helper_results),
          {x, value} <- Enum.zip(h.examples, got),
          value != x["result"] do
        "#{h.component}.#{h.name}(#{Enum.map_join(x["args"], ", ", &inspect/1)}) gives #{inspect(value)} in Solid, not #{inspect(x["result"])}"
      end

    assert failures == [], Enum.join(failures, "\n")
  end

  defp compare(title, %{"live_view" => %{"error" => e}}),
    do: ["#{title}: the LiveView render failed: #{e}"]

  defp compare(title, %{"solid" => %{"error" => e} = solid}),
    do: ["#{title}: the Solid render failed: #{e}" | logged(title, solid)]

  defp compare(title, %{"live_view" => lv, "solid" => solid}) do
    checks =
      for {target, r} <- [{"LiveView", lv}, {"Solid", solid}],
          item <- r["failures"] || [],
          do: "#{title}: #{target} check: #{item}"

    parity =
      if lv["tree"] == solid["tree"],
        do: [],
        else: [
          "#{title}: the targets render different trees:\n  LiveView: #{Jason.encode!(lv["tree"])}\n  Solid:    #{Jason.encode!(solid["tree"])}"
        ]

    checks ++ logged(title, solid) ++ parity
  end

  defp logged(title, solid),
    do: for(item <- solid["errors"] || [], do: "#{title}: Solid logged #{inspect(item)}")
end
