defmodule Brewery.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      BreweryWeb.Telemetry,
      Brewery.Repo,
      {DNSCluster, query: Application.get_env(:brewery, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Brewery.PubSub},
      BreweryWeb.Presence,
      {Oban,
       AshOban.config(
         Application.fetch_env!(:brewery, :ash_domains),
         Application.fetch_env!(:brewery, Oban)
       )},
      # Start a worker by calling: Brewery.Worker.start_link(arg)
      # {Brewery.Worker, arg},
      # Start to serve requests, typically the last entry
      BreweryWeb.Endpoint,
      {AshAuthentication.Supervisor, [otp_app: :brewery]}
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Brewery.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    BreweryWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
