defmodule Pyro.Studio.Spec.Formatter do
  @moduledoc """
  An ExUnit formatter that collects the results of the browser specs (the
  tests with a `:spec` tag, see `Pyro.Studio.Spec`) and writes them with
  `Pyro.Studio.Specs.write/1` at the end of the run, for the `spec_results`
  MCP tool. A run without specs writes nothing, so the last spec run stays.
  """

  use GenServer

  alias Pyro.Studio.Specs

  @impl true
  def init(_opts), do: {:ok, []}

  @impl true
  def handle_cast({:test_finished, %ExUnit.Test{tags: %{spec: spec} = tags} = test}, results) do
    case status(test.state) do
      nil ->
        {:noreply, results}

      {status, error} ->
        result = %{
          "component" => tags[:spec_component],
          "spec" => spec,
          "target" => to_string(tags[:target]),
          "status" => status,
          "error" => error
        }

        {:noreply, [result | results]}
    end
  end

  def handle_cast({:suite_finished, _times}, [_ | _] = results) do
    Specs.write(%{
      "browser" => "Chromium (headless, Playwright)",
      "at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "results" => Enum.sort_by(results, &{&1["component"], &1["spec"], &1["target"]})
    })

    {:noreply, results}
  end

  def handle_cast(_event, results), do: {:noreply, results}

  defp status(nil), do: {"pass", nil}

  defp status({:failed, failures}) do
    message =
      Enum.map_join(failures, "\n", fn {kind, reason, stack} ->
        kind |> Exception.format_banner(reason, stack) |> String.slice(0, 2000)
      end)

    {"fail", message}
  end

  defp status({:invalid, _module}), do: {"fail", "setup_all failed"}
  defp status(_excluded_or_skipped), do: nil
end
