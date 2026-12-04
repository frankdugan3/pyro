defmodule Pyro.Gen.TypeScript do
  @moduledoc """
  Compiles the TypeScript that the emitters write.

  An emitter writes a package as `<package>/src/**/*.ts` and
  `<package>/tsconfig.json`. This step writes them to a temporary directory,
  checks them with `tsc` and writes the declarations, and strips the types
  with esbuild. It returns the emitted files with `<package>/**/*.js` and
  `<package>/**/*.d.ts` added, so `Pyro.Gen` writes and checks them like any
  other output.

  The `npm` package compiles first, so the other packages, such as `solid`,
  read its declarations through the `paths` of their `tsconfig.json`.

  A package whose `tsconfig.json` sets `"jsx": "preserve"` is a source
  package, such as the Solid components: `tsc` checks it, and its sources
  ship as they are, because the application compiles their JSX with the
  compiler of its framework. esbuild does not run on it.

  A type error raises `Pyro.Gen.TypeScript.Error`. It means that an emitter,
  a controller or the runtime has a bug.
  """

  defmodule Error do
    @moduledoc "A type error in generated or controller TypeScript."
    defexception [:package, :output]

    @impl true
    def message(%{package: package, output: output}),
      do: "The generated TypeScript of #{package} has type errors:\n#{output}"
  end

  # `.js` sources are controllers, which `allowJs` compiles with the rest.
  @source ~r{^([^/]+)/(src/.+\.(?:tsx?|js)|tsconfig\.json)$}

  @doc """
  The `tsconfig.json` of a generated package. `paths` maps module names to
  files; `{{npm}}` in a path stands for `Pyro.NPM.root/0`, so the output
  holds no machine paths. The `tsconfig.json` only builds the package, so
  `compile/1` leaves it out of the output.
  """
  def tsconfig(paths \\ %{}, opts \\ []) do
    %{
      "compilerOptions" => %{
        "target" => "ES2022",
        "module" => "ESNext",
        "moduleResolution" => "Bundler",
        "lib" => ["ES2023", "DOM", "DOM.Iterable"],
        "strict" => true,
        "declaration" => true,
        "emitDeclarationOnly" => true,
        "rootDir" => "src",
        "outDir" => "out",
        "erasableSyntaxOnly" => true,
        "verbatimModuleSyntax" => true,
        "noUnusedLocals" => true,
        "skipLibCheck" => true,
        "types" => [],
        "allowJs" => Keyword.get(opts, :allow_js, false),
        "paths" => paths
      },
      "include" => ["src"]
    }
    |> Jason.encode_to_iodata!(pretty: true)
    |> then(&[&1, "\n"])
  end

  @doc "Compiles the TypeScript packages in `files`. Returns every file."
  def compile(files) do
    packages =
      files
      |> Enum.flat_map(fn {path, _} ->
        case Regex.run(@source, path) do
          [_, package, "tsconfig.json"] -> [package]
          _ -> []
        end
      end)
      |> Enum.uniq()
      |> Enum.sort_by(&if(&1 == "npm", do: 0, else: 1))

    if packages == [] do
      files
    else
      built = build(files, packages)
      Enum.reject(files, fn {path, _} -> String.ends_with?(path, "/tsconfig.json") end) ++ built
    end
  end

  defp build(files, packages) do
    tmp = Path.join(System.tmp_dir!(), "pyro-gen-ts-#{System.unique_integer([:positive])}")

    try do
      for {path, contents} <- files, Regex.match?(@source, path) do
        full = Path.join(tmp, path)
        File.mkdir_p!(Path.dirname(full))
        contents = IO.iodata_to_binary(contents)

        contents =
          if String.ends_with?(path, "tsconfig.json"),
            do: String.replace(contents, "{{npm}}", Pyro.NPM.root()),
            else: contents

        File.write!(full, contents)
      end

      Enum.flat_map(packages, &build_package(tmp, &1))
    after
      File.rm_rf(tmp)
    end
  end

  defp build_package(tmp, package) do
    dir = Path.join(tmp, package)
    tsconfig = dir |> Path.join("tsconfig.json") |> File.read!() |> Jason.decode!()

    if get_in(tsconfig, ["compilerOptions", "jsx"]) == "preserve",
      do: check_package(tmp, package),
      else: compile_package(tmp, dir, package)
  end

  defp check_package(tmp, package) do
    case Pyro.Tools.cmd(
           :typescript,
           ["-p", Path.join(package, "tsconfig.json"), "--pretty", "false"],
           cd: tmp
         ) do
      {_, 0} -> []
      {output, _} -> raise Error, package: package, output: output
    end
  end

  defp compile_package(tmp, dir, package) do
    src = Path.join(dir, "src")

    entries =
      Path.wildcard(Path.join(src, "**/*.{ts,tsx,js}"))
      |> Enum.reject(&String.ends_with?(&1, ".d.ts"))

    # tsc leaves its outDir out of the inputs, so both tools write to `out/`.
    # The output is copied into the package directory afterwards, where the
    # next packages read the declarations.
    out = Path.join(dir, "out")

    Pyro.Tools.cmd!(
      :esbuild,
      entries ++
        [
          "--outdir=#{out}",
          "--outbase=#{src}",
          "--target=es2022",
          "--format=esm",
          "--jsx=automatic",
          "--log-level=warning",
          "--charset=utf8"
        ]
    )

    case Pyro.Tools.cmd(
           :typescript,
           ["-p", Path.join(package, "tsconfig.json"), "--pretty", "false"],
           cd: tmp
         ) do
      {_, 0} -> :ok
      {output, _} -> raise Error, package: package, output: output
    end

    File.cp_r!(out, dir)

    for file <- Path.wildcard(Path.join(out, "**/*")),
        File.regular?(file),
        do: {Path.join(package, Path.relative_to(file, out)), File.read!(file)}
  end
end
