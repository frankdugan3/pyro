defmodule Pyro.Studio.SolidTarget do
  @moduledoc """
  Builds the bundle that renders story cells with the generated Solid
  components, for the Solid previews.

  The sources of `solid/src` below the dist root are compiled with Solid's
  compiler (DOM output, the development build, so Solid reports its
  diagnostics in the preview's console), as `@solidjs/vite-plugin` does in
  an app, and bundled by esbuild with `priv/solid/preview.ts`, which reads
  the cell from the page. The bundle is built again whenever a source
  changes. The packages come from `Pyro.NPM`, and Node 26 runs through
  mise.
  """

  @key {__MODULE__, :bundle}
  @priv Path.expand("../../priv/solid", __DIR__)

  @packages [
    {"solid-js", "2.0.3"},
    {"@solidjs/web", "2.0.3"},
    {"@solidjs/signals", "2.0.3"},
    {"seroval", "1.8.2"},
    {"seroval-plugins", "1.8.0"},
    {"csstype", "3.2.3"},
    {"@solidjs/compiler", "2.0.3"}
  ]

  @doc "The path of the bundle, built if the sources changed. Returns `{:ok, path}` or `{:error, message}`."
  def bundle(dist \\ Pyro.Studio.dist_path()) do
    files =
      dist
      |> Path.join("solid/src/**/*")
      |> Path.wildcard()
      |> Enum.filter(&File.regular?/1)
      |> Enum.sort()

    stamp = Enum.map(files, &{&1, File.stat!(&1).mtime})

    case :persistent_term.get(@key, nil) do
      {^stamp, path} ->
        if File.exists?(path), do: {:ok, path}, else: build(dist, files, stamp)

      _ when files == [] ->
        {:error,
         "no Solid output in #{Path.join(dist, "solid")}; run `mix pyro.gen` with the Solid framework"}

      _ ->
        :global.trans({__MODULE__, self()}, fn -> build(dist, files, stamp) end)
    end
  end

  defp build(dist, files, stamp) do
    dir = Path.join(Path.dirname(Pyro.NPM.root()), "studio-solid")

    with {:ok, path} <- build_in(dir, dist, files, "preview.ts", :dom, packages()) do
      :persistent_term.put(@key, {stamp, path})
      {:ok, path}
    end
  end

  @doc """
  Builds `entry` (a file path) with the Solid sources of `dist` into `dir`,
  which must be next to `Pyro.NPM.root()` so the packages resolve. `mode`
  is `:dom` (the browser bundle) or `:ssr` (a Node module that renders to
  strings with `renderToString`). `extra` are more `{name, version}`
  packages to install. The entry imports the components from
  `./solid/src/index` and their helpers from `./helpers`. Returns
  `{:ok, bundle_path}` or `{:error, message}`.
  """
  def build_entry(dir, entry, mode, extra \\ [], dist \\ Pyro.Studio.dist_path()) do
    files =
      dist
      |> Path.join("solid/src/**/*")
      |> Path.wildcard()
      |> Enum.filter(&File.regular?/1)
      |> Enum.sort()

    File.mkdir_p!(dir)
    File.cp!(entry, Path.join(dir, Path.basename(entry)))
    build_in(dir, dist, files, Path.basename(entry), mode, packages() ++ extra)
  end

  defp build_in(dir, dist, files, entry, mode, packages) do
    with {:ok, node} <- node_cmd() do
      Pyro.NPM.install_all!(packages)
      File.rm_rf!(Path.join(dir, "solid"))

      for file <- files do
        target = Path.join([dir, "solid", Path.relative_to(file, Path.join(dist, "solid"))])
        File.mkdir_p!(Path.dirname(target))
        File.cp!(file, target)
      end

      File.cp!(Path.join(@priv, "compile.mjs"), Path.join(dir, "compile.mjs"))

      if entry == "preview.ts",
        do: File.cp!(Path.join(@priv, "preview.ts"), Path.join(dir, "preview.ts"))

      File.write!(Path.join(dir, "helpers.ts"), helpers_entry(files))

      [cmd | args] = node
      out = Path.rootname(entry) <> if(mode == :ssr, do: ".mjs", else: ".js")

      # The SSR module runs in Node: esbuild picks Solid's server build by
      # the `node` condition, and leaves the other packages to Node.
      platform =
        if mode == :ssr,
          do: ["--platform=node", "--packages=external"],
          else: ["--platform=browser"]

      with {_, 0} <-
             System.cmd(cmd, args ++ ["compile.mjs", "solid/src", to_string(mode)],
               cd: dir,
               stderr_to_stdout: true
             ),
           {_, 0} <-
             Pyro.Tools.cmd(
               :esbuild,
               [entry, "--bundle", "--format=esm"] ++
                 platform ++
                 [
                   "--conditions=development",
                   "--target=es2022",
                   "--log-level=warning",
                   "--outfile=#{out}"
                 ],
               cd: dir
             ) do
        {:ok, Path.join(dir, out)}
      else
        {output, _status} -> {:error, "the Solid #{mode} bundle failed:\n#{output}"}
      end
    end
  end

  # The helpers of every component, by file name (`avatar`), which the
  # preview puts on `window.__pyroHelpers` so the browser test can run
  # their examples.
  defp helpers_entry(files) do
    names =
      for file <- files,
          String.ends_with?(file, ".helpers.ts"),
          do: Path.basename(file, ".helpers.ts")

    imports =
      names
      |> Enum.with_index()
      |> Enum.map_join(fn {name, i} ->
        ~s|import * as h#{i} from "./solid/src/#{name}.helpers";\n|
      end)

    entries =
      names
      |> Enum.with_index()
      |> Enum.map_join(", ", fn {name, i} -> ~s|#{Jason.encode!(name)}: h#{i}| end)

    "// Generated by Pyro Studio: the helpers of the library.\n#{imports}export const helpers: Record<string, Record<string, unknown>> = { #{entries} };\n"
  end

  defp packages, do: @packages ++ [compiler_binary()]

  @doc "The command that runs Node 26 through mise: `{:ok, [cmd | args]}` or `{:error, message}`."
  def node_cmd do
    with mise when is_binary(mise) <- System.find_executable("mise"),
         {_, 0} <-
           System.cmd(mise, ["exec", "node@26", "--", "node", "--version"],
             stderr_to_stdout: true
           ) do
      {:ok, [mise, "exec", "node@26", "--", "node"]}
    else
      _ -> {:error, "the Solid previews need Node 26 through mise (`mise use node@26`)"}
    end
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
end
