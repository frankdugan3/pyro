defmodule Pyro.Design.ExtendTest do
  use ExUnit.Case, async: true

  alias Pyro.Dsl.Error

  @moduletag :tmp_dir
  @base Path.expand("../../support/design.json", __DIR__)

  setup %{tmp_dir: tmp} do
    base = Path.join(tmp, "base/design.json")
    File.mkdir_p!(Path.dirname(base))
    File.cp!(@base, base)
    %{tmp: tmp, base: base}
  end

  defp write(tmp, name, json) do
    path = Path.join(tmp, name)
    File.write!(path, json)
    path
  end

  test "an extension adds and removes icons, and merges named entries", %{tmp: tmp} do
    path =
      write(tmp, "app.json", ~S"""
      {
        "extends": "base/design.json",
        "icons": {
          "beer": {"path": "M1 1h2"},
          "x": null
        },
        "concepts": [
          {"name": "control", "sizes": [{"name": "sm", "description": "A small control, in the app."}]},
          {"name": "status", "variants": [{"name": "danger", "icon": "beer"}]}
        ]
      }
      """)

    # The base's danger status shows "x": the extension that removes it
    # gives the variant another icon.
    assert {:ok, design, []} = Pyro.Design.load(path)
    assert Map.has_key?(design.icons, "beer")
    assert Map.has_key?(design.icons, "plus")
    refute Map.has_key?(design.icons, "x")

    control = Pyro.IR.Design.concept(design, :control)
    sm = Enum.find(control.sizes, &(&1.name == :sm))
    assert sm.description == "A small control, in the app."
    # The rest of the size and of the concept comes from the base.
    assert sm.properties[:block_size]
    assert Enum.map(control.variants, & &1.name) == [:solid, :outline, :ghost]
  end

  test "an error in the extension points at the extending file", %{tmp: tmp} do
    path =
      write(tmp, "app.json", ~S"""
      {
        "extends": "base/design.json",
        "concepts": [
          {"name": "control", "layout": {"display": "table"}}
        ]
      }
      """)

    assert {:error, opts} = Pyro.Design.load(path)
    assert opts[:why] =~ "display"
    assert Error.anno_file(opts[:location]) == path
    assert Error.anno_line(opts[:location]) == 4
  end

  test "a cycle and a missing base are errors", %{tmp: tmp} do
    a = write(tmp, "a.json", ~S|{"extends": "b.json"}|)
    write(tmp, "b.json", ~S|{"extends": "a.json"}|)
    assert {:error, opts} = Pyro.Design.load(a)
    assert opts[:why] =~ "extends it again"

    missing = write(tmp, "m.json", ~S|{"extends": "nope/design.json"}|)
    assert {:error, opts} = Pyro.Design.load(missing)
    assert opts[:why] =~ "does not exist"
  end

  test "mix pyro.design writes the app's tokens, icons and icon names", %{tmp: tmp} do
    path =
      write(
        tmp,
        "app.json",
        ~S|{"extends": "base/design.json", "icons": {"beer": {"path": "M1 1h2"}}}|
      )

    out = Path.join(tmp, "out")

    ExUnit.CaptureIO.capture_io(fn -> Mix.Tasks.Pyro.Design.run([path, "--out", out]) end)

    assert File.read!(Path.join(out, "css/icons.css")) =~ ~s(.pyro-icon[data-icon="beer"])
    assert File.read!(Path.join(out, "css/tokens.css")) =~ "--pyro-"
    assert File.read!(Path.join(out, "icons.exs")) =~ "config :pyro, icons: ~w(beer plus x)"
    assert File.read!(Path.join(out, "icons.d.ts")) =~ ~s("beer": true;)
    assert File.regular?(Path.join(out, "design/tokens.dtcg.json"))
  end
end
