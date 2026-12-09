defmodule Pyro.Solid.AppTest do
  # An app's components (`Pyro.App`), emitted to Solid
  # (`Pyro.Emitter.Solid.App`), with the fixture app of
  # `../pyro/test/support/app`. Each file is a snapshot in
  # `test/snapshots/app`; `PYRO_SNAPSHOTS=update mix test` rewrites them.
  # The app passes `tsc` against the library's package.
  use ExUnit.Case, async: false

  alias Pyro.Emitter.Solid
  alias Pyro.Emitter.Solid.App, as: Emitter
  alias Pyro.Gen.TypeScript
  alias Pyro.Library.Info

  @app Pyro.TestApp.UI
  @components [Pyro.TestApp.BatchList, Pyro.TestApp.BatchRow]
  @snapshots Path.expand("../snapshots/app", __DIR__)

  test "the files of the app's components" do
    files = Pyro.App.files(@app, @components)

    assert Enum.map(files, &elem(&1, 0)) == [
             "tmp/test_app/solid/batch-list.tsx",
             "tmp/test_app/solid/batch-list.css",
             "tmp/test_app/solid/batch-row.tsx",
             "tmp/test_app/solid/batch-row.css"
           ]

    for {path, contents} <- files, do: snapshot!(Path.basename(path), contents)
  end

  test "an app without pages has no routes file" do
    assert Emitter.routes(@app, @components) == nil
  end

  test "one component, and its CSS" do
    {"batch-list.tsx", tsx} = Emitter.component(@app, Pyro.TestApp.BatchList)

    # Library components from the package, app components from their file.
    assert tsx =~ ~s(import { ExEntries, ExSlotArgs } from "@exemplars/solid";)
    assert tsx =~ ~s(import { BatchRow } from "./batch-row";)
    # No class names but the root's, from the app's prefix.
    assert [_] = Regex.scan(~r/class=/, tsx)
    assert tsx =~ ~s(class={["brew-batch-list", pyroP.class]})

    # Every component has a stylesheet: its root's base rules, and its style.
    {"batch-list.css", list_css} = Emitter.css(@app, Pyro.TestApp.BatchList)
    assert list_css =~ ".brew-batch-list"
    assert tsx =~ ~s(import "./batch-list.css";)
    {"batch-row.css", css} = Emitter.css(@app, Pyro.TestApp.BatchRow)
    assert css =~ "font-weight: bold"

    # The app's design and prefix.
    assert css =~ "@layer brew.components"
    assert css =~ ".brew-batch-row"

    {"batch-row.tsx", row} = Emitter.component(@app, Pyro.TestApp.BatchRow)
    assert row =~ ~s(import "./batch-row.css";)
  end

  test "the app passes tsc against the library's package" do
    lib = Info.ir(Pyro.TestApp.Library)
    package = Map.new(Solid.emit(lib, []))

    tsconfig =
      package
      |> Map.fetch!("solid/tsconfig.json")
      |> IO.iodata_to_binary()
      |> Jason.decode!()
      |> put_in(["compilerOptions", "paths", "@exemplars/solid"], ["../solid/src/index.ts"])
      |> Jason.encode!(pretty: true)

    app =
      for {path, contents} <- Pyro.App.files(@app, @components),
          String.ends_with?(path, ".tsx"),
          do: {"app/src/" <> Path.basename(path), contents}

    # The bundler's types declare the stylesheets (Vite's `vite/client`).
    css = {"app/src/css.d.ts", ~s(declare module "*.css";\n)}

    TypeScript.compile(Enum.to_list(package) ++ app ++ [css, {"app/tsconfig.json", tsconfig}])
  end

  defp snapshot!(name, contents) do
    path = Path.join(@snapshots, name)
    contents = IO.iodata_to_binary(contents)

    if System.get_env("PYRO_SNAPSHOTS") == "update" or not File.exists?(path) do
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, contents)
    else
      assert contents == File.read!(path),
             "#{name} changed. Review the diff, then run with PYRO_SNAPSHOTS=update."
    end
  end
end
