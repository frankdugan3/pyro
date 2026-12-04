import Config

# The time zones of the tests. `Pyro.DateFormat` (`local_day/2`,
# `local_minutes/2`) and the generated `Live.Format` name `Tz` themselves.
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# The CLDR data of the locales of the test libraries.
config :localize, allow_runtime_locale_download: true
