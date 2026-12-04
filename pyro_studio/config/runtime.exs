import Config

if port = System.get_env("PORT") do
  config :pyro_studio, Pyro.Studio.Web.Endpoint, http: [port: String.to_integer(port)]
end

if config_env() == :prod do
  config :pyro_studio, Pyro.Studio.Web.Endpoint,
    http: [ip: {127, 0, 0, 1}, port: 4242],
    secret_key_base:
      System.get_env("SECRET_KEY_BASE") || Base.encode64(:crypto.strong_rand_bytes(48))
end
