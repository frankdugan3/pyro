defmodule Pyro.Studio.Specs do
  @moduledoc """
  Results of the browser specs.

  The specs in `test/pyro_studio/specs/` open story previews in headless
  Chromium (`mix test` in pyro_studio). After the run, the test formatter
  `Pyro.Studio.Spec.Formatter` writes the results to `path/0`, and the
  `spec_results` MCP tool reads them there, so the Studio that runs in dev
  sees the last test run.

  A run is a map: `"browser"`, `"at"` (ISO 8601) and `"results"`, a list of
  `%{"component", "spec", "target", "status", "error"}` with `status` `"pass"`
  or `"fail"`.
  """

  @doc """
  The results file: the `:spec_results_path` setting, else
  `_build/browser_specs.json` of pyro_studio, which every Mix env shares.
  """
  def path do
    Application.get_env(:pyro_studio, :spec_results_path) ||
      Path.expand("../../_build/browser_specs.json", __DIR__)
  end

  @doc "Writes a run to `path/0`."
  def write(%{"browser" => _, "at" => _, "results" => results} = run) when is_list(results) do
    File.mkdir_p!(Path.dirname(path()))
    File.write!(path(), Jason.encode_to_iodata!(run, pretty: true))
  end

  @doc "Reads the last run. Returns `{:ok, run}`, or `:none` when there is no readable run."
  def latest do
    with {:ok, body} <- File.read(path()),
         {:ok, %{"results" => results} = run} when is_list(results) <- Jason.decode(body) do
      {:ok, run}
    else
      _ -> :none
    end
  end
end
