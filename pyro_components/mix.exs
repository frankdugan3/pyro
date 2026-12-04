defmodule Pyro.Components.MixProject do
  use Mix.Project

  def project do
    [
      app: :pyro_components,
      version: "0.1.0-dev",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      # Spark records end positions and columns in DSL annotations only with these.
      elixirc_options: [parser_options: [token_metadata: true, parser_columns: true]],
      deps: deps(),
      pyro: [library: Pyro.Components, out: "../dist"],
      docs: docs()
    ]
  end

  # `mix pyro.gen` writes one page per component, with the accepted Studio
  # baselines of its stories as pictures.
  defp docs do
    [
      main: "Pyro.Components",
      extras: Path.wildcard("../dist/exdoc/*.md"),
      groups_for_extras: [Components: ~r{dist/exdoc/}],
      assets: %{"../dist/exdoc/images" => "images"}
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:pyro, path: "../pyro"},
      {:pyro_solid, path: "../pyro_solid"},
      {:igniter, "~> 0.8", only: [:dev, :test]},
      {:ex_check, "~> 0.17", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.39", only: :dev, runtime: false}
    ]
  end
end
