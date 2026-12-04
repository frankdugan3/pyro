defmodule BreweryWeb.Hooks.AllowEctoSandbox do
  @moduledoc """
  The first `on_mount` hook of each live session (the pages of the
  sign-in). In the browser tests (Playwright), it lets the
  LiveView process use the SQL sandbox of the test that opened the page.

  The browser sends the sandbox metadata of the test in its `User-Agent`
  (`PhoenixTest.Playwright.Case` sets it). The endpoint plug
  `Phoenix.Ecto.SQL.Sandbox` does the same for the HTTP requests, and
  `BreweryWeb.PyroManiacSocket` for the socket of the pages.

  The hook does nothing unless `config :brewery, :sql_sandbox, true` is set
  at compile time. Only `config/test.exs` sets it.
  """

  @sandbox? Application.compile_env(:brewery, :sql_sandbox, false)

  def on_mount(:default, _params, _session, socket) do
    if @sandbox? and Phoenix.LiveView.connected?(socket) do
      socket
      |> Phoenix.LiveView.get_connect_info(:user_agent)
      |> Phoenix.Ecto.SQL.Sandbox.allow(Ecto.Adapters.SQL.Sandbox)
    end

    {:cont, socket}
  end
end
