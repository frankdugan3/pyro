defmodule PyroManiac.Solid.MixProject do
  @moduledoc false
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/SunnyCor/hsm"

  def project do
    [
      app: :pyro_maniac_solid,
      version: @version,
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      docs: docs(),
      name: "PyroManiac.Solid",
      source_url: @source_url
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp docs do
    [
      main: "PyroManiac.Solid",
      source_url: @source_url,
      source_url_pattern: "#{@source_url}/blob/main/pyro_maniac_solid/%{path}#L%{line}"
    ]
  end

  defp deps do
    [
      # The git submodule of the monorepo (upstream: frankdugan3/pyro_maniac).
      {:pyro_maniac, path: "../pyro_maniac"},
      {:ash, "~> 3.0"},
      {:spark, "~> 2.0"},
      # The client names of the fields, and the rpc actions of the exposed actions.
      {:ash_typescript, "~> 0.19"},
      # The companion endpoints (a Plug), and the channel of realtime and presence.
      {:phoenix, "~> 1.8"},
      {:phoenix_pubsub, "~> 2.1"},
      {:plug, "~> 1.16"},
      {:jason, "~> 1.4"},
      # The transitions of a `workflow` node.
      {:ash_state_machine, "~> 0.2", optional: true},
      # Pyro (through PyroManiac's `~PYRO` templates) needs it in every env.
      {:sourceror, "~> 1.13"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:picosat_elixir, "~> 0.2", only: :test}
    ]
  end
end
