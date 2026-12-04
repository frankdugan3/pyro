defmodule Pyro.Gen do
  @moduledoc """
  Runs the emitters for a library and writes the output.

  Only files whose contents changed are written, so file watchers and
  timestamps stay quiet.
  """

  alias Pyro.Gen.TypeScript

  @aggregate ~w(stories.json css/components.css css/icons.css)

  @doc """
  Generates the files of `library` into `out`.

  Options:

    * `:check` - when true, writes and removes nothing, and returns the paths that would change.
    * `:partial` - when true, some components failed to compile, so files
      that list every component keep their last good version.
    * `:emitters` - the emitters to run. Defaults to `Pyro.Emitter.core/0` and
      the emitters of each framework in the library.
  """
  def generate(library_ir, out, opts \\ []) do
    emitters =
      Keyword.get_lazy(opts, :emitters, fn ->
        Pyro.Emitter.core() ++ Enum.flat_map(library_ir.frameworks, & &1.emitters())
      end)

    for framework <- library_ir.frameworks,
        Code.ensure_loaded?(framework),
        function_exported?(framework, :npm_packages, 0),
        {name, version} <- framework.npm_packages(),
        do: Pyro.NPM.install!(name, version)

    files =
      library_ir
      |> Pyro.Emitter.run(emitters, root: Keyword.get(opts, :root, File.cwd!()))
      |> TypeScript.compile()

    files =
      if opts[:partial],
        do: Enum.reject(files, fn {path, _} -> path in @aggregate end),
        else: files

    Enum.reduce(files, %{written: [], unchanged: []}, &write_file(&1, &2, out, opts))
    |> Map.update!(:written, &Enum.reverse/1)
    |> Map.update!(:unchanged, &Enum.reverse/1)
    |> Map.put(:removed, remove_stale(files, out, opts))
  end

  defp write_file({path, contents}, acc, out, opts) do
    full = Path.join(out, path)
    contents = IO.iodata_to_binary(contents)

    if File.read(full) == {:ok, contents} do
      %{acc | unchanged: [path | acc.unchanged]}
    else
      unless opts[:check] do
        File.mkdir_p!(Path.dirname(full))
        File.write!(full, contents)
      end

      %{acc | written: [path | acc.written]}
    end
  end

  # The emitters own the top-level directories that they write, such as
  # `live/` and `css/`. A file in one of them that no emitter wrote is stale.
  # A partial run keeps every file, because failed components keep their
  # last good output.
  defp remove_stale(files, out, opts) do
    if opts[:partial] == true, do: [], else: do_remove_stale(files, out, opts)
  end

  defp do_remove_stale(files, out, opts) do
    emitted = MapSet.new(files, &elem(&1, 0))
    owned = files |> Enum.map(fn {path, _} -> path |> Path.split() |> hd() end) |> Enum.uniq()

    removed =
      for dir <- owned,
          full <- Path.wildcard(Path.join([out, dir, "**", "*"])),
          File.regular?(full),
          path = Path.relative_to(full, out),
          not MapSet.member?(emitted, path),
          not build_artifact?(path) do
        unless opts[:check], do: File.rm!(full)
        path
      end

    unless opts[:check], do: Enum.each(owned, &remove_empty_dirs(Path.join(out, &1)))
    removed
  end

  # Removes the directories below `dir` that hold no file, deepest first,
  # such as the directory of an output that is no longer emitted.
  defp remove_empty_dirs(dir) do
    for full <- Path.wildcard(Path.join(dir, "**/*")),
        File.dir?(full),
        not build_artifact?(Path.relative_to(full, dir)) do
      full
    end
    |> Enum.sort_by(&(-length(Path.split(&1))))
    |> Enum.each(fn full -> if File.ls!(full) == [], do: File.rmdir(full) end)
  end

  # A generated Mix project or npm package keeps its dependencies and build
  # next to its sources (`live/deps`, `live/_build`); they are not stale.
  defp build_artifact?(path) do
    path
    |> Path.split()
    |> Enum.any?(
      &(&1 in ~w(_build deps node_modules mix.lock package-lock.json) or
          String.starts_with?(&1, "."))
    )
  end

  @doc """
  Compiles `files` in memory with per-file isolation.

  When a file fails, it is removed and the rest compile again, so every
  component that compiles still gets output. Returns `{modules, diagnostics}`.
  """
  def compile_isolated(files) do
    do_compile(files, [], 0)
  end

  defp do_compile([], diagnostics, _), do: {[], diagnostics}
  defp do_compile(_files, diagnostics, attempt) when attempt > 20, do: {[], diagnostics}

  defp do_compile(files, diagnostics, attempt) do
    case Kernel.ParallelCompiler.compile(files, return_diagnostics: true) do
      {:ok, modules, %{compile_warnings: warnings}} ->
        {modules, diagnostics ++ Enum.map(warnings, &Map.put(&1, :severity, :warning))}

      {:error, errors, %{compile_warnings: warnings}} ->
        failed = errors |> Enum.map(&normalize_file(&1.file)) |> MapSet.new()
        remaining = Enum.reject(files, &MapSet.member?(failed, normalize_file(&1)))

        if length(remaining) == length(files) do
          {[], diagnostics ++ errors ++ warnings}
        else
          do_compile(
            remaining,
            diagnostics ++ errors ++ Enum.map(warnings, &Map.put(&1, :severity, :warning)),
            attempt + 1
          )
        end
    end
  end

  defp normalize_file(nil), do: nil
  defp normalize_file(file), do: Path.expand(file)
end
