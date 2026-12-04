defmodule Mix.Tasks.Pyro.Ts.Build do
  @shortdoc "Builds TypeScript into JavaScript with esbuild"
  @moduledoc """
  Builds TypeScript entry points into JavaScript with the esbuild of
  `Pyro.Tools`. It strips the types and does not check them; `mix pyro.tsc`
  checks them.

      mix pyro.ts.build assets/ts/app.ts --outdir priv/static/assets
      mix pyro.ts.build assets/ts/app.ts --outdir priv/static/assets --bundle
      mix pyro.ts.build assets/ts/app.ts --outdir priv/static/assets --check

  ## Options

    * `--outdir` - the output directory. Required.
    * `--outbase` - the directory whose layout the output keeps. Defaults to
      the common directory of the entry points.
    * `--bundle` - bundle the imports into each entry point. Pass
      `--external` for imports that the browser resolves, such as the
      modules of an import map.
    * `--minify` - minify the output.
    * `--watch` - build again when a source changes. For Phoenix watchers.
    * `--check` - write nothing; fail when an output file is missing or
      differs from a fresh build.
    * `--external` - a module to leave external when bundling. It can repeat.
    * `--define` - `NAME=VALUE`, a global to replace, such as
      `process.env.NODE_ENV=\"production\"`. It can repeat.
    * `--alias` - `MODULE=PATH`, a module to replace when bundling. It can repeat.
    * `--tsconfig` - the `tsconfig.json` whose `paths` esbuild uses, when it
      differs from the one that `tsc` checks.

  `.tsx` sources use esbuild's automatic JSX runtime, with the
  `jsxImportSource` of the `tsconfig.json`.
  """

  use Mix.Task

  @switches [
    outdir: :string,
    outbase: :string,
    bundle: :boolean,
    minify: :boolean,
    watch: :boolean,
    check: :boolean,
    external: :keep,
    define: :keep,
    alias: :keep,
    tsconfig: :string
  ]

  @impl true
  def run(args) do
    {opts, entries} = OptionParser.parse!(args, strict: @switches)
    outdir = opts[:outdir] || Mix.raise("Pass --outdir.")
    if entries == [], do: Mix.raise("Pass at least one entry point.")

    if opts[:check] do
      check!(entries, outdir, opts)
    else
      build!(entries, outdir, opts)
    end
  end

  @doc false
  def esbuild_args(entries, outdir, opts) do
    entries ++
      [
        "--outdir=#{outdir}",
        "--outbase=#{opts[:outbase] || outbase(entries)}",
        "--target=es2022",
        "--format=esm",
        "--log-level=warning",
        "--charset=utf8",
        "--jsx=automatic"
      ] ++
      if(opts[:bundle], do: ["--bundle"], else: []) ++
      Enum.map(Keyword.get_values(opts, :external), &"--external:#{&1}") ++
      Enum.map(Keyword.get_values(opts, :define), &"--define:#{&1}") ++
      Enum.map(Keyword.get_values(opts, :alias), &"--alias:#{&1}") ++
      if(opts[:tsconfig], do: ["--tsconfig=#{opts[:tsconfig]}"], else: []) ++
      if(opts[:minify], do: ["--minify"], else: []) ++
      if opts[:watch], do: ["--watch=forever"], else: []
  end

  defp build!(entries, outdir, opts) do
    env = [{"NODE_PATH", Pyro.NPM.root()}]

    if opts[:watch] do
      Pyro.Tools.cmd(:esbuild, esbuild_args(entries, outdir, opts),
        into: IO.stream(:stdio, :line),
        env: env
      )
    else
      Pyro.Tools.cmd!(:esbuild, esbuild_args(entries, outdir, opts), env: env)
      Mix.shell().info("Built #{length(entries)} entry points into #{outdir}.")
    end
  end

  defp check!(entries, outdir, opts) do
    tmp = Path.join(System.tmp_dir!(), "pyro-ts-check-#{System.unique_integer([:positive])}")

    try do
      Pyro.Tools.cmd!(:esbuild, esbuild_args(entries, tmp, opts),
        env: [{"NODE_PATH", Pyro.NPM.root()}]
      )

      stale =
        for file <- Path.wildcard(Path.join(tmp, "**/*")),
            File.regular?(file),
            rel = Path.relative_to(file, tmp),
            File.read(Path.join(outdir, rel)) != {:ok, File.read!(file)},
            do: Path.join(outdir, rel)

      if stale != [],
        do: Mix.raise("Stale build output: #{Enum.join(stale, ", ")}. Run `mix pyro.ts.build`.")

      Mix.shell().info("The build output in #{outdir} is current.")
    after
      File.rm_rf(tmp)
    end
  end

  defp outbase([entry]), do: Path.dirname(entry)

  defp outbase(entries) do
    entries
    |> Enum.map(&(&1 |> Path.expand() |> Path.dirname() |> Path.split()))
    |> Enum.reduce(fn parts, acc ->
      acc |> Enum.zip(parts) |> Enum.take_while(fn {a, b} -> a == b end) |> Enum.map(&elem(&1, 0))
    end)
    |> Path.join()
  end
end
