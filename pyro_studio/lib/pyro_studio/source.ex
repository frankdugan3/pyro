defmodule Pyro.Studio.Source do
  @moduledoc """
  Reads and writes component source files in the library.
  Writes are allowed only for `.ex` files under the library's `lib` directory.
  Paths with `..`, absolute paths elsewhere and symlinks that leave `lib` are refused.
  """

  alias Pyro.Studio.Diff

  @doc """
  Resolves a path for writing. Relative paths are relative to the library root.
  Returns `{:ok, absolute, relative}` or `{:error, reason}`.
  """
  def resolve_writable(path, library \\ Pyro.Studio.library_path()) when is_binary(path) do
    library = Path.expand(library)
    lib = Path.join(library, "lib")
    absolute = Path.expand(path, library)

    cond do
      String.contains?(path, <<0>>) ->
        {:error, :invalid_path}

      not String.starts_with?(absolute, lib <> "/") ->
        {:error, {:outside_library_lib, path}}

      Path.extname(absolute) != ".ex" ->
        {:error, {:not_an_elixir_source, path}}

      not inside?(real_path(absolute), real_path(lib)) ->
        {:error, {:symlink_escape, path}}

      true ->
        {:ok, absolute, Path.relative_to(absolute, library)}
    end
  end

  @doc "Resolves a path for reading; any file under the library root."
  def resolve_readable(path, library \\ Pyro.Studio.library_path()) when is_binary(path) do
    library = Path.expand(library)
    absolute = Path.expand(path, library)

    if inside?(absolute, library) and inside?(real_path(absolute), real_path(library)) do
      {:ok, absolute}
    else
      {:error, {:outside_library, path}}
    end
  end

  @doc "Reads a file under the library root."
  def read(path, library \\ Pyro.Studio.library_path()) do
    with {:ok, absolute} <- resolve_readable(path, library) do
      File.read(absolute)
    end
  end

  @doc """
  Replaces a source file under `lib` and returns `{:ok, %{path:, diff:, created?:}}`.
  The file's parent directories are created if needed.
  """
  def write(path, contents, library \\ Pyro.Studio.library_path()) when is_binary(contents) do
    with {:ok, absolute, relative} <- resolve_writable(path, library) do
      old =
        case File.read(absolute) do
          {:ok, old} -> old
          {:error, _} -> nil
        end

      with :ok <- File.mkdir_p(Path.dirname(absolute)),
           :ok <- File.write(absolute, contents) do
        {:ok,
         %{
           path: relative,
           diff: Diff.unified(old || "", contents, relative),
           created?: is_nil(old)
         }}
      end
    end
  end

  defp inside?(path, dir), do: path == dir or String.starts_with?(path, dir <> "/")

  @doc "Resolves symlinks in every existing component of a path."
  def real_path(path), do: path |> Path.expand() |> real_path_depth(0)

  defp follow(path, depth) when depth > 32, do: {path, depth}

  defp follow(path, depth) do
    case :file.read_link_all(String.to_charlist(path)) do
      {:ok, target} ->
        target = Path.expand(List.to_string(target), Path.dirname(path))
        {real_path_depth(target, depth + 1), depth + 1}

      {:error, _} ->
        {path, depth}
    end
  end

  defp real_path_depth(path, depth) do
    path
    |> Path.split()
    |> Enum.reduce({"/", depth}, fn segment, {acc, d} -> follow(Path.join(acc, segment), d) end)
    |> elem(0)
  end
end
