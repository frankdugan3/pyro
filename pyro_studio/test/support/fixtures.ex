defmodule Pyro.Studio.Fixtures do
  @moduledoc """
  Helpers for tests that need a writable copy of the fixture library.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Vix.Vips.Image

  def fixtures_path, do: Path.expand("../fixtures", __DIR__)

  @doc "Copies the fixture library to a temp dir and points `library_path` at it."
  def tmp_library do
    dir = Path.join(System.tmp_dir!(), "pyro-studio-lib-#{System.unique_integer([:positive])}")
    File.cp_r!(Path.join(fixtures_path(), "library"), dir)
    put_env(:library_path, dir)
    on_exit(fn -> File.rm_rf(dir) end)
    dir
  end

  @doc "Sets an app env value for the duration of a test."
  def put_env(key, value) do
    old = Application.fetch_env(:pyro_studio, key)
    Application.put_env(:pyro_studio, key, value)

    on_exit(fn ->
      case old do
        {:ok, v} -> Application.put_env(:pyro_studio, key, v)
        :error -> Application.delete_env(:pyro_studio, key)
      end
    end)
  end

  @doc "A solid-colour PNG."
  def png(width, height, rgba \\ [255, 255, 255, 255]) do
    {:ok, img} = Image.build_image(width, height, rgba)
    {:ok, png} = Image.write_to_buffer(img, ".png")
    png
  end

  def fake_mix, do: Path.join(fixtures_path(), "bin/fake_mix")

  @doc "The JSON that the Studio page posts for an annotation of the button's default cell."
  def annotation_params(overrides \\ %{}) do
    Map.merge(
      %{
        "comment" => "Make the corners rounder.",
        "component" => "button",
        "story" => "default",
        "cell" => "default",
        "kind" => "element",
        "rect" => %{"x" => 16, "y" => 16, "width" => 80, "height" => 32},
        "point" => %{"x" => 40, "y" => 30},
        "anchor" => %{
          "steps" => [
            %{"tag" => "pyro-button", "part" => nil, "nth" => nil, "shadow" => false},
            %{"tag" => "button", "part" => "base", "nth" => nil, "shadow" => true}
          ],
          "path" => "pyro-button › ::part(base)",
          "frac" => %{"x" => 0.3, "y" => 0.4375},
          "index" => 0
        },
        "elements" => [
          %{
            "path" => "pyro-button › ::part(base)",
            "tag" => "button",
            "part" => "base",
            "host" => %{"tag" => "pyro-button", "props" => %{"intent" => "action"}},
            "styles" => %{
              "display" => "inline-flex",
              "border-radius" => "4px",
              "padding" => "6px 12px",
              "background-color" => "rgb(37, 99, 235)",
              "margin" => "0px"
            },
            "vars" => %{"--_radius" => "4px"},
            "text" => "Save"
          }
        ],
        "nearby_text" => "Save",
        "theme" => "light",
        "state" => "rest",
        "width" => 800,
        "url" => "http://127.0.0.1:4242/preview/button/default/default?v=0"
      },
      overrides
    )
  end
end
