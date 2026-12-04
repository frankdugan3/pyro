defmodule Pyro.Tools do
  @moduledoc """
  The native binaries that build Pyro's TypeScript: esbuild and the
  TypeScript 7 compiler `tsc`. `Pyro.NPM` fetches the package of this
  platform on first use.

  * esbuild strips the types and bundles or minifies.
  * `tsc` checks the types and writes the `.d.ts` files.

  Set the versions in config:

      config :pyro, :tools, esbuild: "0.28.2", typescript: "7.0.2"
  """

  @defaults [esbuild: "0.28.2", typescript: "7.0.2"]

  @doc "The configured version of a tool."
  def version(tool) do
    Keyword.fetch!(Keyword.merge(@defaults, Application.get_env(:pyro, :tools, [])), tool)
  end

  @doc "The path of the binary of `tool`. Installs the tool when it is missing."
  def bin!(tool) do
    {name, file} = package(tool)
    Pyro.NPM.install!(name, version(tool))
    Pyro.NPM.path(name, file)
  end

  @doc """
  Runs `tool` with `args`. Returns `{output, exit_status}`. Options go to
  `System.cmd/3`; stderr goes to the output.
  """
  def cmd(tool, args, opts \\ []) do
    System.cmd(bin!(tool), args, Keyword.merge([stderr_to_stdout: true], opts))
  end

  @doc "Runs `tool` with `args`. Raises with the output when it fails."
  def cmd!(tool, args, opts \\ []) do
    case cmd(tool, args, opts) do
      {out, 0} -> out
      {out, status} -> raise "#{tool} exited with #{status}:\n#{out}"
    end
  end

  @doc """
  Strips the types of TypeScript `source` with esbuild. Returns JavaScript
  with the statements of the source. esbuild keeps only legal comments, so
  the `.d.ts` files hold the docs.
  """
  def strip_types!(source, opts \\ []) do
    loader = Keyword.get(opts, :loader, "ts")
    path = tmp("in.#{loader}")
    File.write!(path, source)

    try do
      cmd!(:esbuild, [path, "--log-level=warning", "--target=es2022"])
    after
      File.rm(path)
    end
  end

  defp package(:esbuild) do
    case Pyro.NPM.platform() do
      "win32" <> _ = p -> {"@esbuild/#{p}", "esbuild.exe"}
      p -> {"@esbuild/#{p}", "bin/esbuild"}
    end
  end

  defp package(:typescript) do
    case Pyro.NPM.platform() do
      "win32" <> _ = p -> {"@typescript/typescript-#{p}", "lib/tsc.exe"}
      p -> {"@typescript/typescript-#{p}", "lib/tsc"}
    end
  end

  defp tmp(name),
    do: Path.join(System.tmp_dir!(), "pyro-#{System.unique_integer([:positive])}-#{name}")
end
