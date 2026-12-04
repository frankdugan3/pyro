import Config

if config_env() == :test do
  config :ash, default_string_length_count: :codepoints
  # The application of the resources (the companion and the channel).
  config :pyro_maniac_solid, otp_app: :pyro_maniac_solid
  # The RPC of AshTypescript (the bulk actions run over it).
  config :pyro_maniac_solid, ash_domains: [PyroManiac.Solid.Test.Domain]
  config :ash_typescript, manifest: PyroManiac.Solid.Test.AshTypescriptManifest
end
