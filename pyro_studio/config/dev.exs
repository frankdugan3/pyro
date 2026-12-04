import Config

config :pyro_studio, Pyro.Studio.Web.Endpoint,
  # Listens on every interface, so other machines on the network can reach Studio.
  http: [ip: {0, 0, 0, 0}, port: 4242],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "RF3Ghoq2yaCYpqTqa7OoKJbq84cEycC4QrBDGzpoEpa4mThmMNJDTtVFkM/M+cEN",
  # Rebuilds priv/static/studio/*.js from assets/studio/*.ts.
  watchers: [
    pyro_ts:
      {Mix.Tasks.Pyro.Ts.Build, :run,
       [
         Path.wildcard("assets/studio/*.ts") ++
           ["--outdir", "priv/static/studio", "--outbase", "assets/studio", "--watch"]
       ]}
  ],
  live_reload: [
    patterns: [
      ~r"priv/static/studio/.*\.(js|css)$"E,
      ~r"lib/pyro_studio/web/.*\.(ex|heex)$"E
    ]
  ]

config :pyro_studio,
  run_generator_on_start: true,
  watch: true

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true

# axe-core, for the a11y_audit tool. Pyro.NPM fetches it on demand into
# _build/npm/node_modules; `mix pyro.npm.install` fetches it now.
config :pyro, :npm, "axe-core": "4.14.0"
