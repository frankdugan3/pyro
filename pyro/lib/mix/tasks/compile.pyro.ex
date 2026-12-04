defmodule Mix.Tasks.Compile.Pyro do
  @shortdoc "Writes the framework files of the project's Pyro apps"
  @moduledoc """
  Writes the files of the project's apps (`Pyro.App`): for each app, the
  files of its components for each of its frameworks (`Pyro.App.files/2`),
  in the framework's output directory (`solid_output: "..."`).

  It runs after the Elixir compiler, which compiles the components:

      # mix.exs
      def project do
        [compilers: Mix.compilers() ++ [:pyro], ...]
      end

  The apps are the modules in `pyro: [apps: [...]]` of the project's
  config, or else every compiled module of the project that uses
  `Pyro.App`.

  A file is written only when its contents change, to a temporary file
  that is then renamed, so a watcher never sees half a file. A file that
  it wrote before and no app gives any more is deleted (the manifest,
  `compile.pyro`, lists them). When an app fails to emit, it writes and
  deletes nothing, and reports the error.
  """

  use Mix.Task.Compiler

  @manifest "compile.pyro"
  @recursive true

  @impl true
  def run(_args) do
    config = Mix.Project.config()

    case collect(apps(config)) do
      {:ok, files} ->
        {status, _written, _removed} = write(files, manifest())
        {status, []}

      {:error, diagnostics} ->
        Enum.each(diagnostics, &Mix.shell().error(&1.message))
        {:error, diagnostics}
    end
  end

  @impl true
  def manifests, do: [manifest()]

  @impl true
  def clean do
    for path <- read_manifest(manifest()), do: File.rm(path)
    File.rm(manifest())
    :ok
  end

  defp manifest, do: Path.join(Mix.Project.manifest_path(), @manifest)

  defp apps(config) do
    case get_in(config, [:pyro, :apps]) do
      nil ->
        modules = Application.spec(config[:app], :modules) || project_modules(config)
        Enum.filter(modules, &Pyro.App.app?/1)

      apps ->
        apps
    end
  end

  defp project_modules(config) do
    ebin = Path.join(Mix.Project.app_path(config), "ebin")

    case File.ls(ebin) do
      {:ok, files} ->
        for file <- files,
            String.ends_with?(file, ".beam"),
            do: file |> String.replace_suffix(".beam", "") |> String.to_atom()

      _ ->
        []
    end
  end

  @doc """
  The files of every app: `{:ok, [{path, contents}]}`, or `{:error,
  diagnostics}` when one fails to emit.
  """
  def collect(apps) do
    Enum.reduce(apps, {:ok, []}, fn app, acc ->
      result =
        try do
          {:ok, Pyro.App.files(app)}
        rescue
          e -> {:error, diagnostic(app, Exception.message(e))}
        end

      case {acc, result} do
        {{:ok, files}, {:ok, more}} -> {:ok, files ++ more}
        {{:ok, _}, {:error, d}} -> {:error, [d]}
        {{:error, ds}, {:error, d}} -> {:error, ds ++ [d]}
        {{:error, _} = error, {:ok, _}} -> error
      end
    end)
  end

  defp diagnostic(app, message) do
    file = if Pyro.App.app?(app), do: Pyro.App.config(app).file, else: "mix.exs"

    %Mix.Task.Compiler.Diagnostic{
      compiler_name: "pyro",
      file: file,
      position: 0,
      message: "#{inspect(app)}: #{message}",
      severity: :error
    }
  end

  @doc """
  Writes `files` (`[{path, contents}]`) and deletes the files that the
  manifest at `manifest` lists and `files` does not, then records `files`
  in it. A file whose contents are the same is not written. Each write is
  a temporary file renamed over the path.

  Returns `{:ok | :noop, written, removed}`.
  """
  def write(files, manifest) do
    paths = Enum.map(files, &elem(&1, 0))

    case paths -- Enum.uniq(paths) do
      [] -> :ok
      [path | _] -> raise ArgumentError, "two files have the same path: #{path}"
    end

    written =
      for {path, contents} <- files, File.read(path) != {:ok, contents} do
        File.mkdir_p!(Path.dirname(path))
        tmp = path <> ".pyro-tmp"
        File.write!(tmp, contents)
        File.rename!(tmp, path)
        path
      end

    removed =
      for path <- read_manifest(manifest) -- paths, File.exists?(path) do
        File.rm!(path)
        path
      end

    File.mkdir_p!(Path.dirname(manifest))
    File.write!(manifest, :erlang.term_to_binary(paths))

    status = if written == [] and removed == [], do: :noop, else: :ok
    {status, written, removed}
  end

  defp read_manifest(manifest) do
    case File.read(manifest) do
      {:ok, binary} -> :erlang.binary_to_term(binary)
      _ -> []
    end
  rescue
    ArgumentError -> []
  end
end
