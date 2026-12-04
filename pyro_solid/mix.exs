defmodule Pyro.Solid.MixProject do
  use Mix.Project

  def project do
    [
      app: :pyro_solid,
      version: "0.1.0-dev",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      elixirc_options: [parser_options: [token_metadata: true, parser_columns: true]],
      elixirc_paths: elixirc_paths(Mix.env()),
      test_ignore_filters: [~r"^test/fixtures/"],
      description:
        "The Solid 2 adapter of Pyro: it compiles each Pyro component to a native Solid component.",
      package: [files: ~w(lib priv mix.exs README.md)],
      deps: deps()
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:pyro, path: "../pyro"},
      {:jason, "~> 1.4"},
      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false}
    ]
  end
end
