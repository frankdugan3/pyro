defmodule Pyro.Studio do
  @moduledoc """
  Pyro Studio is a dev-only previewer and MCP server for a Pyro component library.
  It reads the library only through generated files and the `mix pyro.gen` command.
  This module holds the configured paths.

  The generated output root (`:dist_path`) has this layout:

    * `stories.json` - the components, their props, stories and expectations
    * `css/` - `tokens.css`, `icons.css` and `components.css`
    * `design/` - `tokens.dtcg.json` and `guidelines.md`
    * `live/` - the LiveView package; `solid/` - the Solid package
    * `docs/` and `exdoc/` - the component docs

  Studio serves the whole root at `/dist`.
  """

  @doc "The root of the component library project."
  def library_path, do: Application.fetch_env!(:pyro_studio, :library_path) |> Path.expand()

  @doc "The root of the generated output (`stories.json`, `css/`, `live/`, `solid/`...)."
  def dist_path, do: Application.fetch_env!(:pyro_studio, :dist_path) |> Path.expand()

  @doc "A path below the generated output root, such as `dist_path(\"css/tokens.css\")`."
  def dist_path(relative), do: Path.join(dist_path(), relative)

  @doc "The `lib` directory of the library. Write tools may only touch files below it."
  def library_lib_path, do: Path.join(library_path(), "lib")

  @doc "The directory that holds accepted visual baselines."
  def snapshots_path, do: Path.join([library_path(), "test", "snapshots"])

  @doc "The URL where the developer opens Studio. Error messages point to it."
  def studio_url do
    Application.get_env(:pyro_studio, :studio_url, "http://127.0.0.1:4242")
    |> String.trim_trailing("/")
  end

  @doc "The site-relative preview path of one story cell."
  def preview_path(component, story, cell, query \\ []) do
    path = "/preview/#{enc(component)}/#{enc(story)}/#{enc(cell)}"

    query =
      query
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> URI.encode_query()

    path <> if(query == "", do: "", else: "?" <> query)
  end

  defp enc(value), do: value |> to_string() |> URI.encode(&URI.char_unreserved?/1)
end
