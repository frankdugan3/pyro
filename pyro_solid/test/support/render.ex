defmodule Pyro.SolidTest.Render do
  @moduledoc false
  # Runs generated Solid components in Node, under Solid's development
  # build: Solid's compiler turns the JSX into DOM code, esbuild bundles it
  # with a scenario from `test/fixtures/render`, and happy-dom gives the
  # DOM. The packages come from `Pyro.NPM`, so no npm install is needed.

  alias Pyro.Frameworks.Solid

  @fixtures Path.expand("../fixtures/render", __DIR__)

  @packages [
    {"@solidjs/compiler", "2.0.3"},
    {"happy-dom", "21.0.4"},
    {"ws", "8.23.1"},
    {"entities", "7.0.1"},
    {"whatwg-mimetype", "3.0.0"},
    {"buffer-image-size", "0.6.4"}
  ]

  @doc "The command that runs node 26 through mise, or nil."
  def node_cmd do
    with mise when is_binary(mise) <- System.find_executable("mise"),
         {_, 0} <-
           System.cmd(mise, ["exec", "node@26", "--", "node", "--version"],
             stderr_to_stdout: true
           ) do
      [mise, "exec", "node@26", "--", "node"]
    else
      _ -> nil
    end
  end

  @doc "Installs the packages of the Solid package, the compiler and the DOM."
  def install! do
    Pyro.NPM.install_all!(Solid.npm_packages() ++ @packages ++ [compiler_binary()])
  end

  # The compiler's native binary for this machine.
  defp compiler_binary do
    suffix =
      case Pyro.NPM.platform() do
        "linux-" <> _ -> "-gnu"
        "win32-" <> _ -> "-msvc"
        _ -> ""
      end

    {"@solidjs/compiler-#{Pyro.NPM.platform()}#{suffix}", "2.0.3"}
  end

  @doc """
  A directory next to the installed `node_modules`, so that the packages
  resolve from it. `fun` gets its path; the directory is removed after.
  """
  def in_dir(fun) do
    dir =
      Path.join(
        Path.dirname(Pyro.NPM.root()),
        "render-test-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(dir)

    try do
      fun.(dir)
    after
      File.rm_rf!(dir)
    end
  end

  @doc """
  Writes the emitted `files` into `dir`, compiles their JSX with Solid's
  compiler (dev build), bundles the `scenario` source with them, and runs
  it in Node over happy-dom. `pyro`'s conformance checker
  (`priv/conformance/checks.js`) is next to the scenario as `./checks.js`.
  Returns `{output, exit_status}`.
  """
  def run(dir, files, scenario) do
    for {path, contents} <- files, String.starts_with?(path, "solid/src/") do
      target = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(target))
      File.write!(target, contents)
    end

    for name <- ["dom.mjs", "compile.mjs"],
        do: File.cp!(Path.join(@fixtures, name), Path.join(dir, name))

    File.cp!(
      Path.join(:code.priv_dir(:pyro), "conformance/checks.js"),
      Path.join(dir, "checks.js")
    )

    File.write!(Path.join(dir, "scenario.ts"), scenario)

    [cmd | args] = node_cmd()

    with {_, 0} <-
           System.cmd(cmd, args ++ ["compile.mjs", "solid/src"], cd: dir, stderr_to_stdout: true),
         {_, 0} <-
           Pyro.Tools.cmd(
             :esbuild,
             [
               "scenario.ts",
               "--bundle",
               "--format=esm",
               "--platform=browser",
               "--conditions=development",
               "--target=es2022",
               "--external:node:*",
               "--log-level=warning",
               "--outfile=scenario.bundle.mjs"
             ],
             cd: dir
           ) do
      System.cmd(cmd, args ++ ["--import", "./dom.mjs", "scenario.bundle.mjs"],
        cd: dir,
        stderr_to_stdout: true
      )
    end
  end
end
