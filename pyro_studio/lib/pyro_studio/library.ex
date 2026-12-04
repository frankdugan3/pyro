defmodule Pyro.Studio.Library do
  @moduledoc """
  Reads the generated files below the dist root: `stories.json` and
  `design/tokens.dtcg.json`.
  Studio never loads the component library itself, only these files.
  Missing or broken files read as empty data, so Studio keeps running.
  """

  @empty_stories %{
    "prefix" => "pyro",
    "themes" => [],
    "default_theme" => nil,
    "modes" => [],
    "components" => []
  }

  @doc """
  Keeps the valid mode choices of `chosen` (a map or keyword list of mode name
  to value, such as `%{"density" => "compact"}`, or request params): the
  modes of the catalog, with a value of the mode other than its default.
  Returns `%{name => value}`.
  """
  def valid_modes(stories, chosen) when is_map(chosen) or is_list(chosen) do
    chosen = Map.new(chosen, fn {k, v} -> {to_string(k), v} end)

    for %{"name" => name, "values" => values} = mode <- stories["modes"] || [],
        value = chosen[name],
        value in values,
        value != mode["default"],
        into: %{},
        do: {name, value}
  end

  def valid_modes(_stories, _chosen), do: %{}

  @doc "The `<html>` attributes that force the valid modes of `chosen`: `[{attribute, value}]`."
  def mode_attributes(stories, chosen) do
    modes = valid_modes(stories, chosen)

    for %{"name" => name, "attribute" => attribute} <- stories["modes"] || [],
        value = modes[name],
        do: {attribute, value}
  end

  @doc "Loads `stories.json`. Returns an empty catalog when it is missing or invalid."
  def stories(dist_path \\ Pyro.Studio.dist_path()) do
    case read_json(Path.join(dist_path, "stories.json")) do
      {:ok, %{} = data} -> Map.merge(@empty_stories, data)
      _ -> @empty_stories
    end
  end

  @doc "Loads `tokens.dtcg.json`, or `nil`."
  def tokens(dist_path \\ Pyro.Studio.dist_path()) do
    case read_json(Path.join([dist_path, "design", "tokens.dtcg.json"])) do
      {:ok, %{} = data} -> data
      _ -> nil
    end
  end

  @doc "Reads and decodes a JSON file."
  def read_json(path) do
    with {:ok, body} <- File.read(path) do
      Jason.decode(body)
    end
  end

  @doc "Finds a component by name, tag or module in a stories catalog."
  def component(stories, key) when is_map(stories) and is_binary(key) do
    Enum.find(stories["components"] || [], fn c ->
      key in [c["name"], c["tag"], c["module"]]
    end)
  end

  @doc "Finds a story of a component. A `nil` name picks the first story."
  def story(component, name \\ nil)
  def story(nil, _name), do: nil
  def story(component, nil), do: List.first(component["stories"] || [])

  def story(component, name) do
    Enum.find(component["stories"] || [], &(&1["name"] == to_string(name)))
  end

  @doc "Finds a cell of a story. A `nil` id picks the first cell."
  def cell(story, id \\ nil)
  def cell(nil, _id), do: nil
  def cell(story, nil), do: List.first(story["cells"] || [])
  def cell(story, id), do: Enum.find(story["cells"] || [], &(&1["id"] == to_string(id)))

  @doc "Looks up a component, story and cell in one go."
  def lookup(stories, component, story \\ nil, cell \\ nil) do
    with {:component, %{} = c} <- {:component, component(stories, to_string(component))},
         {:story, %{} = s} <- {:story, story(c, story)},
         {:cell, %{} = cell} <- {:cell, cell(s, cell)} do
      {:ok, c, s, cell}
    else
      {what, nil} -> {:error, {:not_found, what}}
    end
  end

  @doc """
  The component's source file relative to the workspace root, such as
  `pyro_components/lib/pyro/components/button.ex`, or `nil`.
  """
  def source_path(%{"source" => source}) when is_binary(source),
    do: Path.join("pyro_components", source)

  def source_path(_), do: nil
end
