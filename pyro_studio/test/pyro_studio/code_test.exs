defmodule Pyro.Studio.CodeTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Code

  @component %{"name" => "dialog", "tag" => "pyro-dialog", "source" => "lib/c/dialog.ex"}

  setup %{tmp_dir: tmp} do
    library = Path.join(tmp, "library")
    dist = Path.join(tmp, "dist")

    files = %{
      "library/lib/c/dialog.ex" => ~s|component do\n  controller "controllers/dialog.ts"\nend\n|,
      "library/lib/c/controllers/dialog.ts" =>
        ~s|import { trap } from "./shared/modal.js";\nimport x from "pkg";\n|,
      "library/lib/c/controllers/shared/modal.ts" =>
        ~s|import { focus } from "./focus.js";\nimport { trap } from "../dialog.js";\n|,
      "library/lib/c/controllers/shared/focus.ts" => "export const focus = 1;\n",
      "dist/live/lib/pyro/components/live/dialog.ex" => "live\n",
      "dist/live/test/dialog_test.exs" => "test\n",
      "dist/live/lib/pyro/components/live/dialog_other.ex" => "not it\n",
      "dist/solid/src/dialog.tsx" => String.duplicate("x", 1_000_010),
      "dist/solid/src/dialog.helpers.ts" => "export function trap() {}\n"
    }

    for {path, body} <- files do
      path = Path.join(tmp, path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, body)
    end

    %{opts: [library: library, dist: dist]}
  end

  @moduletag :tmp_dir

  test "the source tab lists the module, its controller and the imports, transitively", %{
    opts: opts
  } do
    [source | _] = Code.tabs(@component, opts)
    assert source.id == "source"

    assert Enum.map(source.files, & &1.label) ==
             ~w(dialog.ex controllers/dialog.ts controllers/shared/modal.ts controllers/shared/focus.ts)

    assert hd(source.files).path == "lib/c/dialog.ex"
  end

  test "adapter tabs hold the component's generated files; empty adapters have no tab", %{
    opts: opts
  } do
    tabs = Code.tabs(@component, opts)
    assert Enum.map(tabs, & &1.id) == ~w(source helpers live solid)

    assert Enum.map(Code.tab(tabs, "helpers").files, & &1.path) == ~w(solid/src/dialog.helpers.ts)

    assert Enum.map(Code.tab(tabs, "live").files, & &1.path) ==
             ~w(live/lib/pyro/components/live/dialog.ex live/test/dialog_test.exs)

    assert Enum.map(Code.tab(tabs, "solid").files, & &1.path) == ~w(solid/src/dialog.tsx)
  end

  test "file picks by path, else the first, and read cuts off large files", %{opts: opts} do
    tabs = Code.tabs(@component, opts)
    live = Code.tab(tabs, "live")

    assert Code.file(live, "live/test/dialog_test.exs").path =~ "test"
    assert Code.file(live, "../../etc/passwd").path =~ "live/dialog.ex"

    assert {:ok, "test\n"} = Code.read(Code.file(live, "live/test/dialog_test.exs"), opts)

    {:ok, big} = Code.read(hd(Code.tab(tabs, "solid").files), opts)
    assert big =~ "cut off at 1000000 bytes"
  end

  test "the CSS tab shows the component's block of components.css", %{tmp_dir: tmp, opts: opts} do
    css =
      Enum.join(
        [
          "/* Generated. */",
          "/* Pyro.Components.Other */",
          ".pyro-other {}",
          "",
          "/* Pyro.Components.Dialog */",
          ".pyro-dialog { color: red; }",
          "",
          "/* Pyro.Components.Last */",
          ".pyro-last {}",
          ""
        ],
        "\n"
      )

    File.mkdir_p!(Path.join(tmp, "dist/css"))
    File.write!(Path.join(tmp, "dist/css/components.css"), css)

    component = Map.put(@component, "module", "Pyro.Components.Dialog")
    tabs = Code.tabs(component, opts)
    assert Enum.map(tabs, & &1.id) == ~w(source css helpers live solid)

    [file] = Code.tab(tabs, "css").files
    assert file.path == "css/components.css"

    assert {:ok, "/* Pyro.Components.Dialog */\n.pyro-dialog { color: red; }\n"} =
             Code.read(file, opts)

    refute Code.tab(Code.tabs(Map.put(@component, "module", "Pyro.Components.None"), opts), "css")
  end

  test "a component without a source file has only adapter tabs", %{opts: opts} do
    tabs = Code.tabs(%{@component | "source" => "lib/c/missing.ex"}, opts)
    refute Code.tab(tabs, "source")
    assert Code.tab(tabs, "solid")
  end
end
