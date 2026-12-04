defmodule Mix.Tasks.Pyro.Gen do
  @shortdoc "Generates the output of a Pyro component library"
  @moduledoc """
  Generates the output of a Pyro component library.

      mix pyro.gen
      mix pyro.gen --check
      mix pyro.gen --diagnostics json

  The project config names the library and the output root:

      def project do
        [pyro: [library: MyApp.Components, out: "../dist"], ...]
      end

  ## Options

    * `--check` - writes nothing. Fails if generation would change a file.
    * `--diagnostics json` - compiles each file in isolation, generates the
      output of every component that compiles and prints one JSON object on
      the last line of standard output. Components that fail keep their last
      good output. Pyro Studio uses this mode.
    * `--out DIR` - overrides the output root.
  """

  use Mix.Task

  alias Pyro.Dsl.Error
  alias Pyro.Library.Info

  @impl true
  def run(args) do
    {opts, _} =
      OptionParser.parse!(args, strict: [check: :boolean, diagnostics: :string, out: :string])

    config =
      Mix.Project.config()[:pyro] ||
        Mix.raise("Set `pyro: [library: MyLibrary, out: \"dist\"]` in the project config.")

    library = Keyword.fetch!(config, :library)
    out = Path.expand(opts[:out] || Keyword.get(config, :out, "dist"))
    check_annotations()

    case opts[:diagnostics] do
      nil -> run_normal(library, out, opts)
      "json" -> run_diagnostics(library, out)
      other -> Mix.raise("Unknown diagnostics format #{inspect(other)}. Use `json`.")
    end
  end

  # DSL errors point at exact positions only when Spark can record columns
  # and end positions. Editors and language servers read those positions.
  defp check_annotations do
    parser =
      Mix.Project.config()
      |> Keyword.get(:elixirc_options, [])
      |> Keyword.get(:parser_options, [])

    unless parser[:token_metadata] == true and parser[:parser_columns] == true do
      IO.warn(
        "Set `elixirc_options: [parser_options: [token_metadata: true, parser_columns: true]]` " <>
          "in the project config, so DSL errors carry columns and end positions for editors.",
        []
      )
    end
  end

  # A message with no translation falls back to English; say which.
  defp warn_missing_translations(lib) do
    for {locale, missing} <- Pyro.Messages.missing(lib), missing != [] do
      keys =
        missing
        |> Enum.take(5)
        |> Enum.map_join(", ", fn {context, m} -> "#{context}:#{m.key}" end)

      more = if length(missing) > 5, do: " and #{length(missing) - 5} more", else: ""

      Mix.shell().info(
        "warning: #{length(missing)} messages have no #{locale} translation (#{keys}#{more}); " <>
          "they show the English text. Run `mix pyro.messages.extract` and translate them."
      )
    end
  end

  defp run_normal(library, out, opts) do
    Mix.Task.run("compile", [])
    Mix.Task.run("app.config", [])
    lib = library |> Info.ir() |> with_version()
    warn_missing_translations(lib)

    case Info.check(lib) do
      [] -> :ok
      [first | _] -> Error.raise!(first)
    end

    result = Pyro.Gen.generate(lib, out, check: opts[:check] == true)

    cond do
      opts[:check] == true and (result.written != [] or result.removed != []) ->
        Mix.raise(
          "Generated files are out of date: #{Enum.join(result.written ++ result.removed, ", ")}. Run `mix pyro.gen`."
        )

      opts[:check] ->
        Mix.shell().info("Generated files are up to date.")

      true ->
        Mix.shell().info(
          "Wrote #{length(result.written)} files, removed #{length(result.removed)}, #{length(result.unchanged)} unchanged, in #{Path.relative_to_cwd(out)}."
        )
    end
  end

  # The generated packages get the version of the library's application.
  # The library is in this project; when its application is not loaded (the
  # diagnostics mode compiles the files in memory), the project has it.
  defp with_version(%Pyro.IR.Library{version: nil} = lib),
    do: %{lib | version: Mix.Project.config()[:version]}

  defp with_version(lib), do: lib

  defp run_diagnostics(library, out) do
    diagnostics_file =
      Path.join(System.tmp_dir!(), "pyro-diagnostics-#{System.unique_integer([:positive])}.jsonl")

    System.put_env("PYRO_DIAGNOSTICS_FILE", diagnostics_file)
    Mix.Task.run("deps.loadpaths", [])
    Mix.Task.run("loadpaths", [])
    Code.put_compiler_option(:ignore_module_conflict, true)

    files =
      Mix.Project.config()
      |> Keyword.get(:elixirc_paths, ["lib"])
      |> Enum.flat_map(&Path.wildcard(Path.join(&1, "**/*.ex")))
      |> Enum.sort()

    {_modules, compile_diagnostics} = Pyro.Gen.compile_isolated(files)

    pyro_errors = read_diagnostics(diagnostics_file)
    File.rm(diagnostics_file)

    diagnostics =
      merge(pyro_errors, Enum.map(compile_diagnostics, &compile_diagnostic/1))

    result = generate(library, out, diagnostics)
    IO.puts(Jason.encode!(result))
  end

  defp generate(library, out, diagnostics) do
    if Code.ensure_loaded?(library) and function_exported?(library, :spark_dsl_config, 0) do
      modules = Info.components(library)

      # A module from an earlier build stays loaded when its file fails now,
      # so a component also fails when its source file has an error.
      failed_files =
        for %{severity: "error", file: file} when is_binary(file) <- diagnostics,
            into: MapSet.new(),
            do: Path.expand(file)

      {ok, failed} =
        Enum.split_with(modules, fn module ->
          Pyro.Component.component?(module) and
            not MapSet.member?(
              failed_files,
              Path.expand(to_string(module.module_info(:compile)[:source]))
            )
        end)

      lib = library |> Info.ir(components: ok) |> with_version()
      library_errors = lib |> Info.check() |> Enum.map(&error_map/1)

      {written, unchanged, removed, emit_errors} =
        try do
          result = Pyro.Gen.generate(lib, out, partial: failed != [])
          {result.written, result.unchanged, result.removed, []}
        rescue
          error in Spark.Error.DslError ->
            {[], [], [],
             [
               %{
                 severity: "error",
                 code: nil,
                 module: inspect(error.module),
                 message: Exception.message(error),
                 path: Enum.map(error.path || [], &to_string/1)
               }
               |> with_location(error.location)
             ]}

          error in Pyro.Gen.TypeScript.Error ->
            {[], [], [],
             [
               %{
                 severity: "error",
                 code: "type_error",
                 module: nil,
                 message: Exception.message(error),
                 path: [error.package]
               }
               |> with_location(nil)
             ]}
        end

      diagnostics = diagnostics ++ library_errors ++ emit_errors

      components =
        Enum.map(
          lib.components,
          &%{
            module: inspect(&1.module),
            tag: &1.root_class,
            status: "ok",
            file: &1.file && Path.relative_to_cwd(&1.file)
          }
        ) ++
          Enum.map(
            failed,
            &%{module: inspect(&1), tag: nil, status: "error", file: file_of(&1, diagnostics)}
          )

      %{
        status: if(Enum.any?(diagnostics, &(&1.severity == "error")), do: "error", else: "ok"),
        written: written,
        unchanged: unchanged,
        removed: removed,
        components: components,
        diagnostics: diagnostics
      }
    else
      %{
        status: "error",
        written: [],
        unchanged: [],
        removed: [],
        components: [],
        diagnostics: diagnostics
      }
    end
  end

  defp file_of(module, diagnostics) do
    Enum.find_value(diagnostics, fn d -> d[:module] == inspect(module) && d[:file] end)
  end

  defp read_diagnostics(file) do
    case File.read(file) do
      {:ok, text} ->
        text
        |> String.split("\n", trim: true)
        |> Enum.map(&Jason.decode!(&1, keys: :atoms))

      _ ->
        []
    end
  end

  # A Pyro error appears twice: as structured data and as a compile
  # diagnostic. Keep the structured one.
  defp merge(pyro, compile) do
    rest =
      Enum.reject(compile, fn d ->
        Enum.any?(pyro, fn e ->
          Path.expand(e.file || "") == Path.expand(d.file || "") and
            (e.line == d.line or (is_binary(e.why) and String.contains?(d.message || "", e.why)))
        end)
      end)

    Enum.map(pyro, &Map.update(&1, :file, nil, fn f -> f && Path.relative_to_cwd(f) end)) ++ rest
  end

  defp compile_diagnostic(d) do
    {line, column} =
      case d.position do
        {l, c} -> {l, c}
        l when is_integer(l) -> {l, nil}
        _ -> {nil, nil}
      end

    %{
      severity: to_string(d.severity),
      code: nil,
      module: nil,
      file: d.file && Path.relative_to_cwd(d.file),
      line: line,
      column: column,
      path: [],
      why: nil,
      fix: nil,
      suggestions: [],
      message: d.message
    }
  end

  defp error_map(opts) do
    error = Error.build(opts)

    opts
    |> Error.to_map()
    |> Map.merge(%{severity: "error", message: Exception.message(error)})
  end

  defp with_location(map, nil), do: Map.merge(map, %{file: nil, line: nil, column: nil})

  defp with_location(map, anno) do
    Map.merge(map, %{
      file: Error.anno_file(anno) |> then(&(&1 && Path.relative_to_cwd(&1))),
      line: Error.anno_line(anno),
      column: Error.anno_column(anno)
    })
  end
end
