defmodule Mix.Tasks.PyroManiac.Gen.Cheatsheet do
  @shortdoc "Writes documentation/directives.cheatmd from the directive modules"
  @moduledoc """
  #{@shortdoc}.

      mix pyro_maniac.gen.cheatsheet

  The cheatsheet is `PyroManiac.Directive.cheatsheet/0`. A test fails
  while the file is stale.
  """
  use Mix.Task

  @path "documentation/directives.cheatmd"

  @impl Mix.Task
  def run(_argv) do
    Mix.Task.run("compile")
    File.write!(@path, PyroManiac.Directive.cheatsheet())
    Mix.shell().info("Wrote #{@path}")
  end
end
