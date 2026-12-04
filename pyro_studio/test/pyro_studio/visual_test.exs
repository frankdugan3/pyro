defmodule Pyro.Studio.VisualTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Capture
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Visual
  alias Vix.Vips.Image
  alias Vix.Vips.Operation

  test "identical images have no changed pixels" do
    png = Fixtures.png(20, 10, [10, 20, 30, 255])

    assert {:ok, %{changed_pixels: 0, changed_percent: +0.0, total_pixels: 200}} =
             Visual.compare(png, png)
  end

  test "different pixels are counted and drawn" do
    {:ok, base} = Image.build_image(20, 10, [255, 255, 255, 255])
    {:ok, patch} = Image.build_image(5, 2, [0, 0, 0, 255])
    {:ok, changed} = Operation.insert(base, patch, 0, 0)
    {:ok, a} = Image.write_to_buffer(changed, ".png")
    b = Fixtures.png(20, 10, [255, 255, 255, 255])

    assert {:ok, diff} = Visual.compare(a, b)
    assert diff.changed_pixels == 10
    assert diff.changed_percent == 5.0
    assert Capture.png_size(diff.diff_png) == {20, 10}
    refute diff.size_changed
  end

  test "tolerance ignores small differences" do
    a = Fixtures.png(4, 4, [100, 100, 100, 255])
    b = Fixtures.png(4, 4, [103, 100, 100, 255])
    assert {:ok, %{changed_pixels: 16}} = Visual.compare(a, b)
    assert {:ok, %{changed_pixels: 0}} = Visual.compare(a, b, tolerance: 5)
  end

  test "images of different sizes are compared on a shared canvas" do
    assert {:ok, diff} = Visual.compare(Fixtures.png(10, 10), Fixtures.png(10, 5))
    assert diff.size_changed
    assert {diff.width, diff.height} == {10, 10}
    assert diff.changed_pixels == 50
  end

  test "RGB images without alpha load" do
    {:ok, img} = Image.build_image(3, 3, [1, 2, 3])
    {:ok, png} = Image.write_to_buffer(img, ".png")
    assert {:ok, loaded} = Visual.load(png)
    assert Image.bands(loaded) == 4
  end

  test "baselines are stored per component, story and cell" do
    root = Path.join(System.tmp_dir!(), "pyro-snap-#{System.unique_integer([:positive])}")
    png = Fixtures.png(2, 2)

    assert Visual.baseline_path("button", "matrix", "a-b", root) ==
             Path.join(root, "button/matrix/a-b.png")

    assert {:error, {:no_baseline, _}} =
             Visual.read_baseline("button", "default", "default", root)

    assert {:ok, path} = Visual.accept("button", "default", "default", png, root)
    assert {:ok, ^png, ^path} = Visual.read_baseline("button", "default", "default", root)
    assert_raise ArgumentError, fn -> Visual.baseline_path("..", "x", "y", root) end
    assert_raise ArgumentError, fn -> Visual.baseline_path("a/b", "x", "y", root) end
    File.rm_rf!(root)
  end

  test "contact sheets lay cells out in a grid with a legend" do
    cells = for i <- 1..5, do: {"cell #{i}", Fixtures.png(30 + i, 20)}
    assert {:ok, sheet} = Visual.contact_sheet(cells, columns: 3)

    assert length(sheet.legend) == 5
    assert [%{label: "cell 1", x: 12, y: 34}, %{label: "cell 2", x: 59} | _] = sheet.legend
    assert %{label: "cell 4", x: 12} = Enum.at(sheet.legend, 3)
    assert Capture.png_size(sheet.png) == {sheet.width, sheet.height}
    assert sheet.width == 3 * 35 + 4 * 12
    assert is_boolean(sheet.labels?)
  end
end
