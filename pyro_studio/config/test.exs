import Config

# The browser tests (`@tag :browser`) load preview pages from this server in
# headless Chromium. Port 0: the OS picks a free port for each run, so runs
# can overlap; test_helper.exs sets `:studio_url` to the port it got.
config :pyro_studio, Pyro.Studio.Web.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 0],
  url: [host: "127.0.0.1"],
  secret_key_base: "nN5ZghsC0rW58pbqjRDsoSuNBzmJ0wVQecu54vW7LvqVcwBzUzDbmym7AUtMGKBe",
  server: true

fixtures = Path.expand("../test/fixtures", __DIR__)

config :pyro_studio,
  library_path: Path.join(fixtures, "library"),
  dist_path: Path.join(fixtures, "dist"),
  plans_path: Path.join(fixtures, "plans"),
  generator_command: {Path.join(fixtures, "bin/fake_mix"), ["ok"]},
  test_command: {Path.join(fixtures, "bin/fake_mix_test"), []},
  test_app_path: fixtures,
  capture_timeout: 2_000,
  capture_max_bytes: 1_000_000,
  annotations_path: Path.join(System.tmp_dir!(), "pyro_annotations_test"),
  annotation_max_bytes: 50_000,
  mcp_http: true

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view, enable_expensive_runtime_checks: true

# axe-core, for the a11y_audit tool. The unit tests use a fake package in
# test/fixtures/axe-core and never fetch; the browser test fetches the real one.
config :pyro, :npm, "axe-core": "4.14.0"

config :pyro_studio,
  axe_dir: Path.join(fixtures, "axe-core"),
  axe_install: false
