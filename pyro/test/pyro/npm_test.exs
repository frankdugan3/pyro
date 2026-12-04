defmodule Pyro.NPMTest do
  # The tests change PYRO_NPM_DIR and the application env, which the
  # TypeScript tests read, so they run after the async tests.
  use ExUnit.Case, async: false

  alias Pyro.NPM

  doctest Pyro.NPM

  setup do
    env = System.get_env("PYRO_NPM_DIR")
    config = Application.fetch_env(:pyro, :npm_dir)
    dir = Path.join(System.tmp_dir!(), "pyro-npm-test-#{System.unique_integer([:positive])}")

    on_exit(fn ->
      if env, do: System.put_env("PYRO_NPM_DIR", env), else: System.delete_env("PYRO_NPM_DIR")

      case config do
        {:ok, value} -> Application.put_env(:pyro, :npm_dir, value)
        :error -> Application.delete_env(:pyro, :npm_dir)
      end

      File.rm_rf!(dir)
    end)

    System.delete_env("PYRO_NPM_DIR")
    Application.delete_env(:pyro, :npm_dir)
    %{dir: dir}
  end

  defp fake_package!(root, name, json) do
    path = Path.join([root, name, "package.json"])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, json)
  end

  test "the root defaults to _build/npm/node_modules" do
    assert NPM.root() ==
             Path.expand(Path.join([Mix.Project.build_path(), "..", "npm", "node_modules"]))

    assert NPM.root() |> Path.split() |> Enum.take(-3) == ["_build", "npm", "node_modules"]
  end

  test "PYRO_NPM_DIR comes before the config", %{dir: dir} do
    Application.put_env(:pyro, :npm_dir, Path.join(dir, "config"))
    assert NPM.root() == Path.join(dir, "config")

    System.put_env("PYRO_NPM_DIR", Path.join(dir, "env"))
    assert NPM.root() == Path.join(dir, "env")
  end

  test "dir and path are in the root", %{dir: dir} do
    System.put_env("PYRO_NPM_DIR", dir)

    assert NPM.dir("solid-js") == Path.join(dir, "solid-js")
    assert NPM.dir("@types/node") == Path.join([dir, "@types", "node"])

    assert NPM.path("@types/node", "index.d.ts") ==
             Path.join([dir, "@types", "node", "index.d.ts"])
  end

  test "installed_version reads package.json", %{dir: dir} do
    System.put_env("PYRO_NPM_DIR", dir)

    fake_package!(dir, "@scope/pkg", ~s({"name": "@scope/pkg", "version": "1.2.3"}))
    fake_package!(dir, "broken", "{not json")
    fake_package!(dir, "unversioned", ~s({"name": "unversioned"}))

    assert NPM.installed_version("@scope/pkg") == "1.2.3"
    assert NPM.installed_version("missing") == nil
    assert NPM.installed_version("broken") == nil
    assert NPM.installed_version("unversioned") == nil
  end

  test "install! does not fetch a version that is installed", %{dir: dir} do
    System.put_env("PYRO_NPM_DIR", dir)
    fake_package!(dir, "left-pad", ~s({"version": "1.3.0"}))

    assert NPM.install!("left-pad", "1.3.0") == Path.join(dir, "left-pad")
    assert NPM.install_all!([{:"left-pad", "1.3.0"}]) == dir
  end

  test "platform is an npm platform name" do
    assert NPM.platform() =~ ~r/^(linux|darwin|freebsd|win32)-(x64|arm64|arm)$/

    if match?({:unix, :linux}, :os.type()) and
         :erlang.system_info(:system_architecture)
         |> List.to_string()
         |> String.starts_with?("x86_64") do
      assert NPM.platform() == "linux-x64"
    end
  end
end
