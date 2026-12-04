defmodule Mix.Tasks.Pyro.Errors do
  @shortdoc "Writes documentation/errors.md from the DSL error codes"
  @moduledoc """
  Writes `documentation/errors.md`, the index of every DSL error code.

      mix pyro.errors
  """

  use Mix.Task

  alias Pyro.Dsl.Error

  @path "documentation/errors.md"

  @impl true
  def run(_args) do
    File.mkdir_p!(Path.dirname(@path))
    File.write!(@path, render())
    Mix.shell().info("Wrote #{@path}.")
  end

  @doc "Renders the error index."
  def render do
    rows =
      Error.codes()
      |> Enum.sort()
      |> Enum.map_join("\n", fn {code, description} -> "| `#{code}` | #{description} |" end)

    """
    # DSL errors

    Every Pyro DSL error has a stable code. Tools, tests and these docs use it.
    `mix pyro.gen --diagnostics json` and the MCP `validate` tool return it in
    the `code` field.

    | Code | Meaning |
    | --- | --- |
    #{rows}
    """
  end
end
