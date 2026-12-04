defmodule Mix.Tasks.Pyro.Npm.Install do
  @shortdoc "Installs the pinned npm packages of the project"
  @moduledoc """
  Installs the npm packages of `config :pyro, :npm` and the Pyro tools with
  `Pyro.NPM`. It needs no Node or npm.

      config :pyro, :npm, "solid-js": "2.0.3"

  The packages go in `Pyro.NPM.root/0`. Set `config :pyro, :npm_dir` to put
  them elsewhere, such as `assets/node_modules`, where `tsc` and esbuild find
  them with no extra paths.
  """

  use Mix.Task

  @impl true
  def run(_args) do
    Mix.Task.run("loadconfig", [])
    for tool <- [:esbuild, :typescript], do: Pyro.Tools.bin!(tool)
    root = Pyro.NPM.install_all!(Application.get_env(:pyro, :npm, []))
    Mix.shell().info("npm packages are in #{Path.relative_to_cwd(root)}.")
  end
end
