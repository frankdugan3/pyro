defmodule Pyro.Studio.Code do
  @moduledoc """
  The code tabs of a component page: the component's own source and the
  files that each adapter generates for it.

  Studio never loads the library, so the files are found by name:

    * **Source**: the component module (`"source"` in `stories.json`), the
      controllers it names with `controller "…"`, and the relative modules
      those controllers import, transitively (such as `./shared/focus.js`,
      read as `.ts`).
    * **CSS**: the component's block of the generated `css/components.css`.
    * **Helpers**: the generated TypeScript of the component's helpers
      (`solid/src/<file>.helpers.ts`), when it has some.
    * **Adapters**: the generated files below the dist root that belong to
      the component's tag or name. An adapter whose directory is missing, or
      that has no file for the component, has no tab.

  Each tab is `%{id:, label:, files: [%{path:, root:, label:}]}`. `path` is
  relative to `root` (`:library` or `:dist`). A CSS file also has
  `section`, the component module whose block `read/2` returns.
  """

  # The adapters, in tab order. `{tag}`, `{name}` and `{file}` are replaced
  # with the component's root class, name and Solid file name; the patterns
  # are `Path.wildcard/1` globs below the dist root.
  @adapters [
    # The TypeScript half of the component's helpers (`helper` in the DSL).
    {"helpers", "Helpers", ["solid/src/{file}.helpers.ts"]},
    {"live", "LiveView", ["live/lib/**/live/{name}.ex", "live/test/{name}_test.exs"]},
    {"solid", "Solid", ["solid/src/{file}.tsx"]}
  ]

  # The generated CSS of every component is one file; its tab shows the
  # component's block, which starts with the comment
  # `Pyro.Emitter.CSS.marker/1` writes (`/* Pyro.Components.Button */`).
  @css "css/components.css"

  alias Pyro.Studio.Source

  @max_bytes 1_000_000

  @doc "The tab ids that show code, in order (the preview tab is not one of them)."
  def tab_ids, do: ["source", "css" | Enum.map(@adapters, &elem(&1, 0))]

  @doc """
  The code tabs of a component. Tabs without files are left out.
  """
  def tabs(component, opts \\ []) do
    library = Keyword.get(opts, :library, Pyro.Studio.library_path())
    dist = Keyword.get(opts, :dist, Pyro.Studio.dist_path())

    source = %{id: "source", label: "Source", files: source_files(component, library)}

    adapters =
      Enum.map(@adapters, fn {id, label, patterns} ->
        %{id: id, label: label, files: adapter_files(component, patterns, dist)}
      end)

    css = %{id: "css", label: "CSS", files: css_files(component, dist)}

    Enum.reject([source, css | adapters], &(&1.files == []))
  end

  @doc "Finds a tab by id, or `nil`."
  def tab(tabs, id), do: Enum.find(tabs, &(&1.id == id))

  @doc "Picks a file of a tab by path. A missing or unknown path picks the first file."
  def file(%{files: files}, path), do: Enum.find(files, List.first(files), &(&1.path == path))

  @doc """
  Reads a file of a tab. Returns `{:ok, contents}` or `{:error, reason}`.
  Files over #{@max_bytes} bytes are cut off with a note.
  """
  def read(file, opts \\ [])

  def read(%{section: module} = file, opts) when is_binary(module) do
    with {:ok, body} <- read(Map.delete(file, :section), opts) do
      case section(body, module) do
        nil -> {:error, :enoent}
        block -> {:ok, block}
      end
    end
  end

  def read(%{root: root, path: path}, opts) do
    base =
      case root do
        :library -> Keyword.get(opts, :library, Pyro.Studio.library_path())
        :dist -> Keyword.get(opts, :dist, Pyro.Studio.dist_path())
      end

    with {:ok, absolute} <- Source.resolve_readable(path, base),
         {:ok, body} <- File.read(absolute) do
      if byte_size(body) > @max_bytes do
        {:ok, binary_part(body, 0, @max_bytes) <> "\n\n… cut off at #{@max_bytes} bytes."}
      else
        {:ok, body}
      end
    end
  end

  @doc "The absolute path of a file, for copying into an editor."
  def absolute(file, opts \\ [])

  def absolute(%{root: :library, path: path}, opts),
    do: Path.expand(path, Keyword.get(opts, :library, Pyro.Studio.library_path()))

  def absolute(%{root: :dist, path: path}, opts),
    do: Path.expand(path, Keyword.get(opts, :dist, Pyro.Studio.dist_path()))

  defp source_files(%{"source" => source}, library) when is_binary(source) do
    case File.read(Path.join(library, source)) do
      {:ok, body} ->
        controllers =
          Regex.scan(~r/^\s*controller\s+"([^"]+)"/m, body, capture: :all_but_first)
          |> List.flatten()
          |> Enum.map(&Path.join(Path.dirname(source), &1))

        [source | imports(controllers, library, [])]
        |> Enum.map(&Path.relative_to(Path.expand(&1, "/"), "/"))
        |> Enum.uniq()
        |> Enum.filter(&File.regular?(Path.join(library, &1)))
        |> Enum.map(&%{path: &1, root: :library, label: label(&1, source)})

      {:error, _} ->
        []
    end
  end

  defp source_files(_component, _library), do: []

  # The controllers and the modules they import, transitively, in the order
  # found. The controllers import `.js` paths that are `.ts` files in the library.
  defp imports([], _library, seen), do: Enum.reverse(seen)

  defp imports([file | rest], library, seen) do
    file = Path.relative_to(Path.expand(file, "/"), "/")

    if file in seen do
      imports(rest, library, seen)
    else
      imports(rest ++ relative_imports(file, library), library, [file | seen])
    end
  end

  defp relative_imports(file, library) do
    case File.read(Path.join(library, file)) do
      {:ok, body} ->
        ~r/(?:from|import)\s+["'](\.{1,2}\/[^"']+)["']/
        |> Regex.scan(body, capture: :all_but_first)
        |> List.flatten()
        |> Enum.map(&Path.join(Path.dirname(file), String.replace_suffix(&1, ".js", ".ts")))

      {:error, _} ->
        []
    end
  end

  defp css_files(%{"module" => module}, dist) when is_binary(module) do
    with {:ok, body} <- File.read(Path.join(dist, @css)),
         block when is_binary(block) <- section(body, module) do
      [%{path: @css, root: :dist, label: "components.css", section: module}]
    else
      _ -> []
    end
  end

  defp css_files(_component, _dist), do: []

  # The block of `module` in `components.css`: from its marker to the next
  # marker of a component, or the end of the file.
  defp section(body, module) do
    marker = "/* #{module} */\n"

    case String.split(body, marker, parts: 2) do
      [_, rest] ->
        block = rest |> String.split(~r{\n/\* [A-Z][\w.]* \*/\n}, parts: 2) |> hd()
        marker <> String.trim_trailing(block) <> "\n"

      [_] ->
        nil
    end
  end

  defp adapter_files(component, patterns, dist) do
    tag = component["tag"]
    name = component["name"]

    if is_binary(tag) and is_binary(name) do
      patterns
      |> Enum.flat_map(fn pattern ->
        file = get_in(component, ["targets", "solid", "file"]) || String.replace(name, "_", "-")

        pattern =
          pattern
          |> String.replace("{tag}", tag)
          |> String.replace("{name}", name)
          |> String.replace("{file}", file)

        dist |> Path.join(pattern) |> Path.wildcard() |> Enum.sort()
      end)
      |> Enum.filter(&File.regular?/1)
      |> Enum.uniq()
      |> Enum.map(fn absolute ->
        path = Path.relative_to(absolute, dist)
        %{path: path, root: :dist, label: path}
      end)
    else
      []
    end
  end

  # Source files are labelled relative to the component's directory, so the
  # controller reads `controllers/button.ts` and the module its own file name.
  defp label(path, source) do
    dir = Path.dirname(source)
    if String.starts_with?(path, dir <> "/"), do: Path.relative_to(path, dir), else: path
  end
end
