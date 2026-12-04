[
  import_deps: [
    :ash_authentication,
    :ash_state_machine,
    :ash_typescript,
    :ash_authentication_phoenix,
    :ash_phoenix,
    :ash_postgres,
    :ash,
    :reactor,
    :ecto,
    :ecto_sql,
    :phoenix,
    :pyro_maniac,
    :ash_paper_trail
  ],
  subdirectories: ["priv/*/migrations"],
  plugins: [Spark.Formatter, Phoenix.LiveView.HTMLFormatter],
  inputs: ["*.{heex,ex,exs}", "{config,lib,test}/**/*.{heex,ex,exs}", "priv/*/seeds.exs"]
]
