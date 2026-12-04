defmodule Pyro.Studio.MixProject do
  use Mix.Project

  def project do
    [
      app: :pyro_studio,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      test_ignore_filters: [&String.starts_with?(&1, "test/fixtures/")],
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  def cli do
    [preferred_envs: ["test.pixels": :test]]
  end

  def application do
    [
      mod: {Pyro.Studio.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.8"},
      {:phoenix_html, "~> 4.4"},
      {:phoenix_live_reload, "~> 1.7", only: :dev},
      {:phoenix_live_view, "~> 1.2"},
      {:bandit, "~> 1.14"},
      {:jason, "~> 1.4"},
      {:file_system, "~> 1.1"},
      {:vix, "~> 0.42"},
      # The MCP server at /mcp (Pyro.Studio.MCP.Server), and the agent that
      # Studio runs over ACP (Pyro.Studio.Agent). Release candidates, pinned.
      {:arbor_mcp, "== 2.0.0-rc.7"},
      {:arbor_acp, "== 1.0.0-rc.5"},
      {:arbor_acp_adapters, "== 1.0.0-rc.5"},
      {:sourceror, "~> 1.13"},
      # Syntax highlighting of the code tabs (Pyro.Studio.Code). One parser
      # per language the tabs show, plus those injected inside them: HEEx in
      # ~H, comments in Elixir, CSS and JavaScript in HTML.
      {:lumis, "~> 0.10"},
      {:lumis_wasm_elixir, "~> 0.26"},
      {:lumis_wasm_heex, "~> 0.26"},
      {:lumis_wasm_comment, "~> 0.26"},
      {:lumis_wasm_typescript, "~> 0.26"},
      {:lumis_wasm_tsx, "~> 0.26"},
      {:lumis_wasm_javascript, "~> 0.26"},
      {:lumis_wasm_css, "~> 0.26"},
      {:lumis_wasm_html, "~> 0.26"},
      # The plans reader (Pyro.Studio.Plans): Markdown to HTML, with code
      # blocks highlighted by Lumis through the parsers above.
      {:mdex, "~> 0.14"},
      {:lumis_wasm_bash, "~> 0.26"},
      {:lumis_wasm_json, "~> 0.26"},
      # `mix pyro.ts.build` and `mix pyro.tsc` build and check assets/studio/*.ts.
      {:pyro, path: "../pyro", only: [:dev, :test]},
      {:lazy_html, "~> 0.1", only: :test},
      # Drives headless Chromium for the browser tests. Needs the `playwright`
      # executable from mise and the browser from `mise run browsers`.
      {:playwright_ex, "~> 0.16", only: :test},
      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.18", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get"],
      # The browser code of Studio: assets/studio/*.ts, built into
      # priv/static/studio/*.js. The built files are committed; the dev
      # server rebuilds them on change (config/dev.exs).
      "assets.build": [
        "pyro.ts.build #{Enum.join(Path.wildcard("assets/studio/*.ts"), " ")} --outdir priv/static/studio --outbase assets/studio"
      ],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"],
      # Unit tests of the pure browser helpers. Needs node on PATH,
      # for example `mise exec node@26 -- mix test.js`.
      "test.js": ["cmd node --test test/js/*.test.mjs"],
      # The pixel comparison of the targets (tag :pixels, excluded from
      # `mix test`): before a release, and in CI on a tag.
      "test.pixels": [
        "test test/pyro_studio/conformance_pixels_test.exs --include pixels --include browser"
      ]
    ]
  end
end
