# The test endpoint listens on a port that the OS picked (config/test.exs).
{:ok, {_ip, port}} = Pyro.Studio.Web.Endpoint.server_info(:http)
Application.put_env(:pyro_studio, :studio_url, "http://127.0.0.1:#{port}")

# Start every run with an empty annotation store.
:ok = Supervisor.terminate_child(Pyro.Studio.Supervisor, Pyro.Studio.Annotations)
File.rm_rf!(Application.fetch_env!(:pyro_studio, :annotations_path))
{:ok, _} = Supervisor.restart_child(Pyro.Studio.Supervisor, Pyro.Studio.Annotations)

# The browser specs (test/pyro_studio/specs/) write their results for the
# spec_results MCP tool.
#
# The pixel comparison of the conformance test (conformance_pixels_test.exs)
# is slow and runs before a release or on request: `mix test --include pixels`.
ExUnit.start(
  formatters: [ExUnit.CLIFormatter, Pyro.Studio.Spec.Formatter],
  exclude: [:pixels]
)
