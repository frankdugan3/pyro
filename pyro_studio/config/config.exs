import Config

config :pyro_studio,
  library_path: Path.expand("../../pyro_components", __DIR__),
  dist_path: Path.expand("../../dist", __DIR__),
  # The plans reader (/plans): Markdown files of the workspace.
  plans_path: Path.expand("../../plans", __DIR__),
  # The app that runs the generated tests of a component (the run_tests tool).
  test_app_path: Path.expand("../../demos/brewery", __DIR__),
  studio_url: "http://127.0.0.1:4242",
  run_generator_on_start: false,
  watch: false,
  mcp_http: true,
  capture_timeout: 20_000,
  capture_max_bytes: 25_000_000,
  # Annotations: one JSON file per annotation plus its PNG. Resolved and
  # dismissed ones are deleted after the retention period.
  annotations_path: Path.expand("../_build/pyro_annotations", __DIR__),
  annotations_retention_days: 7,
  annotations_max_closed: 200,
  annotation_max_bytes: 5_000_000

config :pyro_studio, Pyro.Studio.Web.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: Pyro.Studio.Web.ErrorHTML],
    layout: false
  ],
  pubsub_server: Pyro.Studio.PubSub,
  live_view: [signing_salt: "swkaSON2"]

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

# The LiveView target formats with `localize` (`<Lib>.Live.Format`), whose
# CLDR data for a story's locale is fetched on first use.
config :localize, allow_runtime_locale_download: true

# The agent that Studio sends requests to (Fix, Review, Ask, annotations,
# new components), started over ACP by Pyro.Studio.Agent. Without a
# `:command` or an `:adapter` there is no agent. Set it for your machine in
# config/local.exs (not committed); see Pyro.Studio.Agent for the options.
config :pyro_studio, :agent, []

# Agents run as subprocesses through arbor_rpc's native helper; fail the
# build when it cannot be compiled instead of failing at the first request.
config :arbor_rpc, native_helper: :required

# The plans reader highlights code blocks with Lumis; this selects the
# MDEx NIF build that includes it.
config :mdex_native, syntax_highlighter: :lumis

import_config "#{config_env()}.exs"

# Settings for this machine, such as the agent. Not committed.
if config_env() != :test and File.exists?(Path.expand("local.exs", __DIR__)),
  do: import_config("local.exs")
