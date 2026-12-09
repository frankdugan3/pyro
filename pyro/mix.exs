defmodule Pyro.MixProject do
  use Mix.Project

  @source_url "https://github.com/frankdugan3/pyro"
  @version "0.4.0-dev"

  def project do
    [
      app: :pyro,
      version: @version,
      elixir: "~> 1.20",
      description:
        "Spark DSL for framework-agnostic web components, with generated framework adapters.",
      elixirc_paths: elixirc_paths(Mix.env()),
      elixirc_options: elixirc_options(Mix.env()),
      start_permanent: Mix.env() == :prod,
      consolidate_protocols: Mix.env() not in [:dev, :test],
      deps: deps(),
      # The snapshot exemplars are outputs of `mix pyro.gen`, not tests.
      test_ignore_filters: [&String.starts_with?(&1, "test/snapshots/")],
      docs: docs(),
      package: package(),
      source_url: @source_url,
      aliases: aliases()
    ]
  end

  def application do
    # `Pyro.NPM` fetches packages with :httpc over TLS and verifies their
    # signatures with :public_key; as a dependency, the code path holds only
    # the applications listed here.
    [extra_applications: [:logger, :inets, :ssl, :public_key]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Spark records columns and end positions in DSL annotations only with these
  # parser options. They apply to the test fixtures only: as a dependency,
  # Pyro defines no DSL modules of its own, and the option makes Mix
  # recompile a path dependency on every build.
  defp elixirc_options(:test), do: [parser_options: [token_metadata: true, parser_columns: true]]
  defp elixirc_options(_), do: []

  defp deps do
    [
      {:spark, "~> 2.7"},
      {:color, "~> 1.0"},
      {:jason, "~> 1.4"},
      # The PO files of the messages (`Pyro.Library.Info.translations/3`).
      {:expo, "~> 1.1"},
      {:sourceror, "~> 1.13"},
      # CLDR data and MessageFormat 2, at generation only: `mix pyro.gen`
      # compiles the messages and the locale table into the outputs.
      {:localize, "~> 1.11"},
      # The time zones of the stories and the parity tests at generation.
      {:tz, "~> 0.28"},
      {:igniter, "~> 0.8", optional: true},
      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false},
      # The exemplar tests render the generated LiveView output.
      {:phoenix_live_view, "~> 1.2", only: :test},
      {:lazy_html, ">= 0.1.0", only: :test}
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "main",
      extras:
        [
          "README.md",
          "documentation/glossary.md",
          "documentation/errors.md",
          "documentation/framework_adapters.md",
          "documentation/expr.cheatmd",
          "documentation/template.cheatmd"
        ] ++ Path.wildcard("documentation/dsls/*.md"),
      groups_for_extras: [DSLs: ~r"documentation/dsls/", Reference: ~r"documentation/"],
      groups_for_modules: [
        DSL: [~r/^Pyro\.Component/, ~r/^Pyro\.Fragments/, ~r/^Pyro\.Library/, ~r/^Pyro\.Template/],
        IR: [~r/^Pyro\.IR/],
        CSS: [~r/^Pyro\.CSS/, ~r/^Pyro\.Formatter/],
        Emitters: [~r/^Pyro\.Emitter/],
        Errors: [~r/^Pyro\.Dsl/, ~r/^Pyro\.Test/]
      ]
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{GitHub: @source_url},
      files: ~w(lib priv documentation mix.exs .formatter.exs README.md)
    ]
  end

  defp aliases do
    [
      "spark.formatter": "spark.formatter --extensions Pyro.Component.Dsl,Pyro.Library.Dsl"
    ]
  end
end
