defmodule Pyro.Studio.Conformance do
  @moduledoc """
  The harness of the conformance tests (`plans/dsl.md` 6), for the library
  in `dist/`:

    * `node_results/1` runs the checks and the tree parity without a
      browser: Node renders every Solid cell with Solid's server build,
      and pyro's checker (`pyro/priv/conformance/checks.js`) runs on that
      HTML and on the LiveView HTML, in happy-dom.
    * `cases/1` and `concurrently/2` serve the browser tests, which open
      each case in each target and theme in headless Chromium, several at
      a time.
  """

  alias Pyro.Studio.{Browser, LiveTarget, SolidTarget}
  alias Pyro.Studio.Web.PreviewController

  @entry Path.expand("../fixtures/conformance/conformance.ts", __DIR__)

  # happy-dom and what it loads, as pyro_solid's render tests have them.
  @dom_packages [
    {"happy-dom", "21.0.4"},
    {"ws", "8.23.1"},
    {"entities", "7.0.1"},
    {"whatwg-mimetype", "3.0.0"},
    {"buffer-image-size", "0.6.4"}
  ]

  @doc "The targets of the browser tests."
  def targets, do: ~w(live_view solid)

  @doc """
  Every story cell and expectation of the library, once each:
  `%{component, story, cell, path, title, checks}`, where `cell` is the
  cell as the preview page has it (`PreviewController.lookup/4`).
  """
  def cells(stories) do
    for c <- stories["components"],
        {story, id, title, checks} <- entries(c) do
      {:ok, _c, _s, cell} = PreviewController.lookup(stories, c["name"], story, id)

      %{
        component: c,
        story: story,
        cell: cell,
        path: "/preview/#{c["name"]}/#{story}/#{id}",
        title: "#{c["name"]} #{title}",
        checks: checks
      }
    end
  end

  defp entries(c) do
    stories =
      for s <- c["stories"] || [], cell <- s["cells"] || [] do
        {s["name"], cell["id"], "story #{s["name"]} cell #{cell["id"]}", s["expect"] || []}
      end

    expectations =
      for {x, i} <- Enum.with_index(c["expectations"] || []) do
        {"_expect", "#{i}", "expectation #{inspect(x["name"])}", x["checks"] || []}
      end

    stories ++ expectations
  end

  @doc """
  The cases of the browser tests: each cell in each of its themes. A matrix
  cell names its theme in its id; the others run in light and dark.
  """
  def cases(stories) do
    for cell <- cells(stories), theme <- themes(cell.cell) do
      Map.merge(cell, %{theme: theme, title: "#{cell.title} (#{theme})"})
    end
  end

  defp themes(%{"id" => id, "theme" => theme}) when is_binary(theme) do
    if String.ends_with?(id, ["--light", "--dark"]), do: [theme], else: ~w(light dark)
  end

  defp themes(_cell), do: ~w(light dark)

  @doc """
  Compiles the LiveView components and every cell's LiveView module, and
  builds the Solid preview bundle, before the browser tests open pages
  concurrently: two pages of the same cell must not compile its module at
  the same time.
  """
  def warm_up!(stories) do
    :ok = LiveTarget.compile(Pyro.Studio.dist_path())
    {:ok, _} = SolidTarget.bundle()
    {:ok, _} = Pyro.Studio.LiveHooks.bundle()
    for cell <- cells(stories), do: LiveTarget.module(stories, cell.component, cell.cell)
    :ok
  end

  @doc """
  The checks and tree of every cell in each target, and the results of the
  helper examples, from Node (`test/fixtures/conformance/conformance.ts`).
  Returns `{cells, %{key => %{"live_view" => r, "solid" => r}}, helper_results}`,
  where `r` has `"failures"` and `"tree"`, or `"error"`, and Solid's `"errors"`
  (what it logged while it rendered).
  """
  def node_results(stories) do
    cells = cells(stories)

    input = %{
      cases: Enum.with_index(cells, fn cell, i -> node_case(stories, cell, i) end),
      helpers: helpers(stories)
    }

    dir =
      Path.join(
        Path.dirname(Pyro.NPM.root()),
        "studio-conformance-#{System.unique_integer([:positive])}"
      )

    try do
      # The entry imports pyro's checker as `./checks.js`, into its bundle.
      File.mkdir_p!(dir)

      File.cp!(
        Path.join(:code.priv_dir(:pyro), "conformance/checks.js"),
        Path.join(dir, "checks.js")
      )

      bundle =
        case SolidTarget.build_entry(dir, @entry, :ssr, @dom_packages) do
          {:ok, bundle} -> bundle
          {:error, message} -> raise message
        end

      File.write!(Path.join(dir, "cases.json"), Jason.encode!(input))
      {:ok, [cmd | args]} = SolidTarget.node_cmd()

      {output, status} =
        System.cmd(
          cmd,
          args ++ ["--conditions=development", bundle, "cases.json", "results.json"],
          cd: dir,
          stderr_to_stdout: true
        )

      status == 0 || raise "the conformance run in Node failed:\n#{output}"

      %{"cases" => results, "helpers" => helper_results} =
        dir |> Path.join("results.json") |> File.read!() |> Jason.decode!()

      {cells, results, helper_results}
    after
      File.rm_rf!(dir)
    end
  end

  defp node_case(stories, cell, i) do
    %{
      key: "#{i}",
      tag: cell.component["tag"],
      checks: cell.checks,
      live_view: live_view_html(stories, cell),
      solid:
        case PreviewController.solid_data(stories, cell.component, cell.cell) do
          {:ok, data} -> %{cell: data}
          {:error, message} -> %{error: message}
        end
    }
  end

  # The cell as `Pyro.Studio.Web.PreviewLive` renders it.
  defp live_view_html(stories, cell) do
    case LiveTarget.module(stories, cell.component, cell.cell) do
      {:ok, module} ->
        render = fn ->
          %{} |> module.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
        end

        locale = cell.cell["locale"]
        LiveTarget.put_locale(stories, cell.cell)
        %{html: if(locale, do: Gettext.with_locale(locale, render), else: render.())}

      {:error, message} ->
        %{error: message}
    end
  rescue
    e -> %{error: Exception.message(e)}
  end

  @doc "The helpers of the library with examples, as `stories.json` lists them, with their component."
  def helpers(stories) do
    for c <- stories["components"], h <- c["helpers"] || [] do
      %{
        component: c["name"],
        name: h["name"],
        file: h["file"],
        ts: h["ts"],
        examples: h["examples"] || []
      }
    end
  end

  @doc """
  The number of pages that the browser tests open at a time. Chromium and
  the endpoint share the machine, so it is at most 8;
  `PYRO_CONFORMANCE_CONCURRENCY` sets another number.
  """
  def concurrency do
    case System.get_env("PYRO_CONFORMANCE_CONCURRENCY") do
      nil -> min(System.schedulers_online(), 8)
      n -> String.to_integer(n)
    end
  end

  @doc """
  Opens a case in a target, in a new page, waits until it is ready, runs
  `fun.(page, frame)` and closes the page. Returns `{:error, message}` when
  the preview failed to render, or `{:ok, fun_result}`.
  """
  def visit(browser, kase, target, fun) do
    {page, frame} = Browser.new_session!(browser)

    try do
      frame
      |> Browser.goto!("#{kase.path}?target=#{target}&theme=#{kase.theme}")
      |> Browser.wait_for!(~s|document.documentElement.hasAttribute("data-pyro-ready")|)

      case Browser.eval!(frame, ~s|document.documentElement.getAttribute("data-pyro-ready")|) do
        error when error not in [nil, ""] -> {:error, error}
        _ -> {:ok, fun.(page, frame)}
      end
    after
      Browser.close_page(page)
    end
  end

  @doc "What the page logged as errors or warnings (Solid's dev diagnostics too)."
  def console(frame), do: Browser.eval!(frame, "window.__pyroErrors || []") || []

  @doc "The names of a target in messages."
  def target_name("live_view"), do: "LiveView"
  def target_name("solid"), do: "Solid"

  @doc "Runs `fun` on every item, `concurrency/0` at a time, and returns the results in order."
  def concurrently(items, fun) do
    items
    |> Task.async_stream(fun, max_concurrency: concurrency(), ordered: true, timeout: :infinity)
    |> Enum.map(fn {:ok, result} -> result end)
  end
end
