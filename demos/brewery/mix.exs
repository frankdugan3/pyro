defmodule Brewery.MixProject do
  use Mix.Project

  def project do
    [
      app: :brewery,
      version: "0.1.0",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: compilers(Mix.env()),
      listeners: [Phoenix.CodeReloader],
      consolidate_protocols: Mix.env() != :dev
    ]
  end

  # `:pyro` writes the Solid files of the app components (BreweryWeb.UI)
  # after the Elixir compiler.
  defp compilers(_env), do: [:phoenix_live_view] ++ Mix.compilers() ++ [:pyro]

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Brewery.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:bcrypt_elixir, "~> 4.0", override: true},
      {:picosat_elixir, "~> 0.2"},
      {:ash_authentication, "~> 4.0"},
      # Pyro needs it in every env.
      {:sourceror, "~> 1.13"},
      # PyroManiac (the resource extensions and the runtime) and its Solid client, in the monorepo.
      {:pyro_maniac, path: "../../pyro_maniac", override: true},
      {:pyro_maniac_solid, path: "../../pyro_maniac_solid"},
      {:pyro_components_live, path: "../../dist/live"},
      # The component library the app components use (`BreweryWeb.UI`), with
      # the Solid emitter that writes them.
      {:pyro_components, path: "../../pyro_components"},
      {:ash_storage, github: "ash-project/ash_storage", branch: "main"},
      {:ash_workflow, "~> 0.13"},
      {:ash_paper_trail, "~> 0.8"},
      # The Markdown of the comments (`PyroManiac.Comments.Markdown`).
      {:mdex, "~> 0.15"},
      # Not on Hex yet (plans/pyro.md, 3.1).
      {:ash_localize, github: "elixir-localize/ash_localize", branch: "main"},
      {:ash_oban, "~> 0.2"},
      {:oban, "~> 2.0"},
      {:ash_state_machine, "~> 0.2"},
      {:ash_typescript, "~> 0.19"},
      {:ash_authentication_phoenix, "~> 2.0"},
      {:ash_phoenix, "~> 2.0"},
      {:ash_postgres, "~> 2.0"},
      {:ash, "~> 3.0"},
      {:igniter, "~> 0.6", only: [:dev, :test]},
      {:phoenix, "~> 1.8"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:phoenix_test_playwright, "~> 0.19", only: :test, runtime: false},
      {:phoenix_live_dashboard, "~> 0.9"},
      {:swoosh, "~> 1.16"},
      {:req, "~> 0.5"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.3"},
      {:bandit, "~> 1.5"}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "assets.setup", "ash.setup", "run priv/repo/seeds.exs", "assets.build"],
      "assets.setup": ["cmd --cd assets npm install"],
      # Brewery's design (design.json extends the library's): its tokens,
      # its icons, and their names for TypeScript and the LiveView Icon.
      "assets.design": ["pyro.design design.json --out assets/src/design"],
      "assets.build": [
        "assets.design",
        "ash_typescript.codegen",
        "cmd --cd assets npm run build"
      ],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ash.setup --quiet", "test"],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]
    ]
  end
end
