defmodule Mix.Tasks.Pyro.Mcp do
  @shortdoc "Runs the Pyro Studio MCP server over stdio"

  @moduledoc """
  Runs the Pyro Studio MCP server over stdio, for MCP clients that cannot use HTTP.

      mix pyro.mcp

  The Studio endpoint is not started. Captures are taken by the Studio page in the
  developer's browser, which talks only to the Studio server, so the capture tools
  (`screenshot`, `contact_sheet`, `snapshot`, `compare`, `accept_baseline`) return an
  error here. Use the streamable HTTP endpoint at `/mcp` on the Studio server for them.
  Logs go to stderr. Compile first (`mix compile`) so compiler output does not reach stdout.
  """

  use Mix.Task

  @impl true
  def run(_args) do
    Mix.Task.run("compile", ["--no-all-warnings"])
    Mix.Task.run("app.config")

    Application.put_env(:pyro_studio, :mcp_stdio, true)
    Application.put_env(:pyro_studio, :watch, false)
    Application.put_env(:pyro_studio, :run_generator_on_start, false)
    Application.put_env(:phoenix, :serve_endpoints, false)

    log_to_stderr()

    {:ok, _} = Application.ensure_all_started(:pyro_studio)

    {:ok, server} =
      Arbor.MCP.Server.start_link(
        handler: Pyro.Studio.MCP.Server,
        transport: :stdio,
        request_timeout_ms: 300_000
      )

    Process.unlink(server)
    ref = Process.monitor(server)

    receive do
      {:DOWN, ^ref, :process, _, _} -> System.halt(0)
    end
  end

  # stdout carries the protocol, so every log line goes to stderr.
  defp log_to_stderr do
    {:ok, config} = :logger.get_handler_config(:default)
    :ok = :logger.remove_handler(:default)

    :ok =
      :logger.add_handler(:default, :logger_std_h, %{
        config: %{type: :standard_error},
        formatter: config.formatter,
        level: config.level
      })
  end
end
