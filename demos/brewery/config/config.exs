# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :ash_typescript,
  manifest: Brewery.AshTypescriptManifest,
  output_file: "assets/src/generated/ash_rpc.ts",
  run_endpoint: "/rpc/run",
  validate_endpoint: "/rpc/validate",
  # Camel case for each segment of a path: a relationship column sorts by
  # `recipe.name` (the built-in :camel_case makes it `recipe/name`).
  input_field_formatter: {PyroManiac.Solid.InputFormatter, :parse},
  output_field_formatter: :camel_case,
  require_tenant_parameters: false,
  generate_zod_schemas: false,
  generate_phx_channel_rpc_actions: false,
  generate_validation_functions: true,
  zod_import_path: "zod",
  zod_schema_suffix: "ZodSchema",
  generate_valibot_schemas: false,
  valibot_import_path: "valibot",
  valibot_schema_suffix: "ValibotSchema",
  phoenix_import_path: "phoenix",
  # The types of ash_localize: a unit goes to the client as its number in
  # the base unit (`PyroManiac.Solid.Rpc`), a percentage as a decimal.
  type_mapping_overrides: [
    {AshLocalize.Types.Volume, "Decimal"},
    {AshLocalize.Types.Percentage, "Decimal"}
  ]

# ash_localize (plans/pyro.md, 3.1): the short names of its types that the
# resources use, the default locale, and the German error messages.
config :ash, :custom_types,
  volume: AshLocalize.Types.Volume,
  percentage: AshLocalize.Types.Percentage

config :ash_localize,
  default_locale: "en",
  error_catalogue: Brewery.ErrorCatalogue

# These enable behaviors that will become the default in the next major
# version of Ash. Setting them now opts your application into the new
# behavior and ensures a seamless upgrade. See the backwards compatibility
# guide for an explanation of each setting:
# https://hexdocs.pm/ash/backwards-compatibility-config.html
config :ash,
  allow_forbidden_field_for_relationships_by_default: true,
  include_embedded_source_by_default?: false,
  show_keysets_for_all_actions?: false,
  default_page_type: :keyset,
  policies: [no_filter_static_forbidden_reads?: false],
  keep_read_action_loads_when_loading?: false,
  default_actions_require_atomic?: true,
  read_action_after_action_hooks_in_order?: true,
  bulk_actions_default_to_errors?: true,
  transaction_rollback_on_error?: true,
  redact_sensitive_values_in_errors?: true,
  default_string_length_count: :codepoints,
  infer_generic_action_reactors?: false,
  many_to_many_destroy_destination_on_match?: true,
  known_types: [AshPostgres.Timestamptz, AshPostgres.TimestamptzUsec]

config :spark,
  formatter: [
    remove_parens?: true,
    "Ash.Resource": [
      section_order: [
        :authentication,
        :token,
        :user_identity,
        :postgres,
        :resource,
        :code_interface,
        :actions,
        :policies,
        :pub_sub,
        :preparations,
        :changes,
        :validations,
        :multitenancy,
        :attributes,
        :relationships,
        :calculations,
        :aggregates,
        :identities
      ]
    ],
    "Ash.Domain": [section_order: [:resources, :policies, :authorization, :domain, :execution]]
  ]

config :brewery,
  ecto_repos: [Brewery.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true],
  ash_domains: [Brewery.Accounts, Brewery.Production]

# Configure the endpoint
config :brewery, BreweryWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: BreweryWeb.ErrorHTML, json: BreweryWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Brewery.PubSub,
  live_view: [signing_salt: "xLX0EDYw"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :brewery, Brewery.Mailer, adapter: Swoosh.Adapters.Local

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# PyroManiac: the realtime module of the resources. The decorations are the
# default set: the Pyro components have no brand colors yet.
config :pyro_maniac,
  realtime: [module: BreweryWeb.Endpoint],
  # The texts of the DSL are msgids of the domain `pyro_maniac` of this
  # backend (`mix pyro_maniac.gettext.extract`); the values of the LiveView
  # pages are formatted by the Pyro library.
  gettext: BreweryWeb.Gettext,
  format: Pyro.Components.Live.Format

# PyroManiac.Solid: the application of the companion and the channel, and
# the presence.
config :pyro_maniac_solid,
  otp_app: :brewery,
  presence: BreweryWeb.Presence,
  identity: {BreweryWeb.PyroManiac, :identity}

# Oban runs the automatic steps of the workflows (AshWorkflow, AshOban), the
# exports, and the purges of stored files.
config :brewery, Oban,
  engine: Oban.Engines.Basic,
  notifier: Oban.Notifiers.Postgres,
  repo: Brewery.Repo,
  queues: [default: 10, workflow: 10, exports: 2, storage: 2],
  plugins: [{Oban.Plugins.Cron, []}]

# The icons of Brewery's design (design.json, which extends the library's):
# the LiveView Icon accepts their names. `mix pyro.design` writes the file.
import_config "../assets/src/design/icons.exs"

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
