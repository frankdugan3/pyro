defmodule Pyro.Design.Extend do
  @moduledoc """
  An app's design that extends another: it names the design it extends and
  gives only what differs.

      {
        "extends": "pyro_components",
        "roles": [{"name": "primary", "seed": "oklch(0.62 0.16 65)"}],
        "icons": {"beer": {"path": "M17 11h1a3 3 0 0 1 0 6h-1..."}}
      }

  `extends` is a package with a design (`design.json` at its root: a
  dependency of the project, its generated LiveView package, or a
  directory of the workspace; `path/2`), or a path to a design file,
  relative to the extending file. The base may extend another design in
  turn.

  The merge rules:

    * objects merge key by key;
    * lists of named entries (roles, concepts, their sizes, states and
      variants, themes, ...) merge by `name`: an entry with a new name is
      added, an entry with a known name merges with it;
    * any other value replaces the base's;
    * `null` removes the key, such as an icon the app does not want.

  The checks of `Pyro.Design.Verify` run on the merged design, and the
  location of an error is in the file that gave the value: the app's file
  when it has the key, else the base's.
  """

  alias Pyro.Dsl.Error

  @doc """
  Resolves `extends` in the decoded `data` of the design at `source`.
  Returns `{:ok, merged, layers}`, where `layers` are the `{source, text}`
  of each file, the extending one first, or `{:error, opts}`.
  """
  def resolve(data, source, text, seen \\ []) do
    case data["extends"] do
      nil ->
        {:ok, data, [{source, text}]}

      name when is_binary(name) ->
        base_path = path(name, source)

        cond do
          Path.expand(base_path) in seen ->
            {:error,
             error(source, "the design #{source} extends #{base_path}, which extends it again.")}

          not File.regular?(base_path) ->
            {:error,
             error(
               source,
               "the design #{source} extends #{inspect(name)}, but #{base_path} does not exist."
             )}

          true ->
            base_text = File.read!(base_path)

            with {:ok, base_data} <- Pyro.Design.decode(base_text, base_path),
                 {:ok, base, layers} <-
                   resolve(base_data, base_path, base_text, [Path.expand(source) | seen]) do
              {:ok, merge(base, drop(data, "extends")), [{source, text} | layers]}
            end
        end

      other ->
        {:error,
         error(source, "`extends` is the name of a package or a path, not #{inspect(other)}.")}
    end
  end

  @doc """
  The file of the design that `name` names, from the design at `source`:
  a path (`"../base.json"`, relative to `source`), or a package, found as

    1. a dependency of the project named `name` (its `design.json`);
    2. its generated LiveView package, a dependency named `<name>_live`
       (`priv/design.json`, which `mix pyro.gen` writes);
    3. a directory `name` with a `design.json` beside the directory of
       `source` or of the working directory, or beside one of their
       parents (a workspace: `demos/brewery` finds `pyro_components`).
  """
  def path(name, source) do
    cond do
      String.ends_with?(name, ".json") or String.contains?(name, "/") ->
        Path.expand(name, Path.dirname(source))

      dep = deps_path(name) ->
        Path.join(dep, "design.json")

      (dep = deps_path(name <> "_live")) && File.regular?(Path.join(dep, "priv/design.json")) ->
        Path.join(dep, "priv/design.json")

      found = workspace_path(name, source) ->
        found

      true ->
        Path.expand("../#{name}/design.json", File.cwd!())
    end
  end

  defp workspace_path(name, source) do
    [Path.dirname(Path.expand(source)), File.cwd!()]
    |> Enum.flat_map(&ancestors/1)
    |> Enum.uniq()
    |> Enum.map(&Path.join([&1, name, "design.json"]))
    |> Enum.find(&File.regular?/1)
  end

  defp ancestors(dir) do
    parent = Path.dirname(dir)
    if parent == dir, do: [dir], else: [dir | ancestors(parent)]
  end

  defp deps_path(name) do
    if Code.ensure_loaded?(Mix.Project) and Mix.Project.get() do
      Map.get(Mix.Project.deps_paths(), String.to_atom(name))
    end
  rescue
    _ -> nil
  end

  @doc "Merges an extension into a base, with the rules of the module documentation."
  def merge(%Jason.OrderedObject{values: base}, %Jason.OrderedObject{values: ext}) do
    merged =
      Enum.reduce(ext, base, fn {key, value}, acc ->
        case {List.keyfind(acc, key, 0), value} do
          {_, nil} -> List.keydelete(acc, key, 0)
          {nil, value} -> acc ++ [{key, value}]
          {{^key, old}, value} -> List.keyreplace(acc, key, 0, {key, merge(old, value)})
        end
      end)

    %Jason.OrderedObject{values: merged}
  end

  def merge(base, ext) when is_list(base) and is_list(ext) do
    if named?(base) and named?(ext) do
      Enum.reduce(ext, base, fn item, acc ->
        case Enum.find_index(acc, &(&1["name"] == item["name"])) do
          nil -> acc ++ [item]
          i -> List.update_at(acc, i, &merge(&1, item))
        end
      end)
    else
      ext
    end
  end

  def merge(_base, ext), do: ext

  defp named?(list),
    do:
      list != [] and
        Enum.all?(list, &(is_struct(&1, Jason.OrderedObject) and is_binary(&1["name"])))

  defp drop(%Jason.OrderedObject{values: values}, key),
    do: %Jason.OrderedObject{values: List.keydelete(values, key, 0)}

  defp error(source, why),
    do: [
      code: :design_invalid,
      module: nil,
      path: [:extends],
      location: Error.source_location(source, 1),
      why: why
    ]
end
