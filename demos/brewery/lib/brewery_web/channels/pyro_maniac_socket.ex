defmodule BreweryWeb.PyroManiacSocket do
  @moduledoc """
  The socket of the Solid interface: the channels of the PyroManiac pages
  (realtime and presence). The user comes from the session of the browser.
  """
  use Phoenix.Socket

  channel "pyro_maniac:page:*", PyroManiac.Solid.Channel

  @impl true
  def connect(_params, socket, connect_info) do
    allow_sandbox(connect_info)
    session = connect_info[:session] || %{}

    case AshAuthentication.Plug.Helpers.authenticate_resource_from_session(
           Brewery.Accounts.User,
           session,
           :brewery,
           []
         ) do
      {:ok, user} -> {:ok, assign(socket, :actor, user)}
      _ -> :error
    end
  end

  @impl true
  def id(socket), do: "users_socket:#{socket.assigns.actor.id}"

  # The browser tests: the socket uses the SQL sandbox of the test.
  if Application.compile_env(:brewery, :sql_sandbox) do
    defp allow_sandbox(%{user_agent: user_agent}) when is_binary(user_agent) do
      metadata = Phoenix.Ecto.SQL.Sandbox.decode_metadata(user_agent)
      Phoenix.Ecto.SQL.Sandbox.allow(metadata, Ecto.Adapters.SQL.Sandbox)
    end
  end

  defp allow_sandbox(_connect_info), do: :ok
end
