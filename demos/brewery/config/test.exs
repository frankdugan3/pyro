import Config

config :brewery, token_signing_secret: "NJm0/HGG2LX0ZdIxDZY2nyu+j2e2sPhM"
config :bcrypt_elixir, log_rounds: 1

config :ash,
  policies: [show_policy_breakdowns?: true],
  keyset_signing_secret: "6sk6Zvlvit1ZZMYg3S76iu63JrQTORlUlV1IuTTCznM",
  disable_async?: true

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :brewery, Brewery.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "pyro_brewery_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :brewery, BreweryWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "vPgHutqoVuSGxxFFGYuW9hFdcVcjI9khThRHrgE+Hba9omWYgUauEehzItOpAfxr",
  server: System.get_env("BREWERY_BROWSER_TESTS") == "1"

# In test we don't send emails
config :brewery, Brewery.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Oban does not run the jobs in the tests (AshOban triggers).
config :brewery, Oban, testing: :manual

# The files of the attachments, in memory.
config :brewery, Brewery.Production.Recipe, storage: [service: {AshStorage.Service.Test, []}]
config :brewery, Brewery.Production.ExportFile, storage: [service: {AshStorage.Service.Test, []}]

# The browser tests (BREWERY_BROWSER_TESTS=1): the endpoint serves on a port,
# and the browser shares the SQL sandbox of each test.
config :brewery, :sql_sandbox, true

# The endpoint serves /assets from priv/static/test_assets (`mise run
# test:browser-assets`), not from the dev watcher's priv/static/assets.
config :brewery, :test_assets, true

# The browser tests (phoenix_test_playwright): the Playwright of mise (the
# `npm:playwright` tool of the workspace), else the one of assets/.
playwright_dir =
  case System.find_executable("playwright") do
    nil -> "./assets"
    bin -> bin |> Path.dirname() |> Path.join("../..") |> Path.expand()
  end

config :phoenix_test,
  otp_app: :brewery,
  endpoint: BreweryWeb.Endpoint,
  playwright: [
    assets_dir: playwright_dir,
    timeout: to_timeout(second: 5),
    browser_launch_timeout: to_timeout(second: 15),
    trace: System.get_env("PW_TRACE", "false") in ~w(t true)
  ]
