import Config

# `Spark.Formatter` removes the parentheses from DSL calls in the modules that
# use these DSLs. Sections keep the order that they have in the source.
config :spark, :formatter,
  remove_parens?: true,
  "Pyro.Component": [],
  "Pyro.Design": [],
  "Pyro.Library": []

# `mix pyro.gen` builds the locale tables from CLDR. A locale that is not
# in the cache of `localize` is downloaded once.
config :localize, allow_runtime_locale_download: true

# The time zones of the stories and of `local_day/2` and `local_minutes/2`
# (`Pyro.DateFormat`) at generation.
config :elixir, :time_zone_database, Tz.TimeZoneDatabase
