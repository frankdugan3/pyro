defmodule Mix.Tasks.Pyro.Gen.TemplateCheatsheet do
  @shortdoc "Writes documentation/template.cheatmd from Pyro.Template.directives/0"
  @moduledoc """
  #{@shortdoc}.

      mix pyro.gen.template_cheatsheet

  A test fails while the file is stale.
  """
  use Mix.Task

  @path "documentation/template.cheatmd"

  @impl Mix.Task
  def run(_argv) do
    Mix.Task.run("compile")
    File.write!(@path, Pyro.Template.cheatsheet())
    Mix.shell().info("Wrote #{@path}")
  end
end
