defmodule Pyro.Studio.Tests do
  @moduledoc """
  Runs the tests that `mix pyro.gen` writes for one component: the
  LiveViewTest file in `dist/live/test`. A test app runs them, because
  they need the framework: the Brewery demo, by default.

      config :pyro_studio,
        test_app_path: "demos/brewery",
        # In tests: a stand-in for `mix test`.
        test_command: {"bin/fake_mix_test", []}
  """

  @doc "The test files of the component `name` that exist."
  def files(name) do
    file = Pyro.Studio.dist_path("live/test/#{name}_test.exs")
    if File.exists?(file), do: [file], else: []
  end

  @doc "The app that runs the tests."
  def app_path, do: :pyro_studio |> Application.fetch_env!(:test_app_path) |> Path.expand()

  @doc """
  Runs `files` in the test app. Returns `{:ok, %{passed?, status, output}}`,
  with the last 80 lines of the output.
  """
  def run(files) do
    {exe, args} = command()

    if exe && File.dir?(app_path()) do
      {output, status} =
        System.cmd(exe, args ++ files,
          cd: app_path(),
          stderr_to_stdout: true,
          env: [{"MIX_ENV", "test"}]
        )

      {:ok, %{passed?: status == 0, status: status, output: tail(output, 80)}}
    else
      {:error, "cannot run the tests: no mix, or no test app at #{app_path()}"}
    end
  end

  defp command do
    case Application.get_env(:pyro_studio, :test_command) do
      {exe, args} -> {exe, args}
      nil -> {System.find_executable("mix"), ["test"]}
    end
  end

  defp tail(output, lines) do
    output |> String.split("\n") |> Enum.take(-lines) |> Enum.join("\n")
  end
end
