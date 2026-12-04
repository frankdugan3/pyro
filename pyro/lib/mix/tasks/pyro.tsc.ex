defmodule Mix.Tasks.Pyro.Tsc do
  @shortdoc "Checks TypeScript with the native tsc"
  @moduledoc """
  Runs the TypeScript 7 compiler of `Pyro.Tools` with no output files.

      mix pyro.tsc
      mix pyro.tsc --project assets/tsconfig.json

  ## Options

    * `--project` - the `tsconfig.json` to check. It can repeat. Defaults
      to `tsconfig.json`.

  Install the npm type packages that a project needs (`@types/node`, for
  example) with `mix pyro.npm.install` first.
  """

  use Mix.Task

  @impl true
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [project: :keep])
    projects = Keyword.get_values(opts, :project)
    projects = if projects == [], do: ["tsconfig.json"], else: projects

    for project <- projects do
      unless File.exists?(project), do: Mix.raise("#{project} does not exist.")

      case Pyro.Tools.cmd(:typescript, ["-p", project, "--noEmit", "--pretty", "false"]) do
        {_, 0} -> Mix.shell().info("#{project}: no type errors.")
        {out, _} -> Mix.raise("#{project} has type errors:\n#{out}")
      end
    end
  end
end
