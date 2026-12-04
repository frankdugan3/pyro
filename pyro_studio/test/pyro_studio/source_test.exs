defmodule Pyro.Studio.SourceTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Source

  setup do
    {:ok, lib: Fixtures.tmp_library()}
  end

  test "allows .ex files under lib", %{lib: lib} do
    assert {:ok, abs, "lib/pyro/components/button.ex"} =
             Source.resolve_writable("lib/pyro/components/button.ex")

    assert abs == Path.join(lib, "lib/pyro/components/button.ex")

    assert {:ok, _, "lib/pyro/new.ex"} =
             Source.resolve_writable(Path.join(lib, "lib/pyro/new.ex"))
  end

  test "refuses paths outside lib", %{lib: lib} do
    for path <- [
          "mix.exs",
          "test/x.ex",
          "../pyro/lib/pyro.ex",
          "lib/../mix.ex",
          "lib/../../evil.ex",
          "/etc/passwd.ex",
          Path.join(lib, "../other/lib/x.ex"),
          "lib",
          "lib-other/x.ex"
        ] do
      assert {:error, {:outside_library_lib, ^path}} = Source.resolve_writable(path), path
    end
  end

  test "refuses non-Elixir files and NUL bytes" do
    assert {:error, {:not_an_elixir_source, _}} = Source.resolve_writable("lib/x.js")
    assert {:error, {:not_an_elixir_source, _}} = Source.resolve_writable("lib/x.exs")
    assert {:error, :invalid_path} = Source.resolve_writable("lib/x\0.ex")
  end

  test "refuses symlinks that leave lib", %{lib: lib} do
    outside = Path.join(System.tmp_dir!(), "pyro-outside-#{System.unique_integer([:positive])}")
    File.mkdir_p!(outside)
    File.ln_s!(outside, Path.join(lib, "lib/escape"))
    File.ln_s!(Path.join(outside, "f.ex"), Path.join(lib, "lib/link.ex"))

    assert {:error, {:symlink_escape, _}} = Source.resolve_writable("lib/escape/x.ex")
    assert {:error, {:symlink_escape, _}} = Source.resolve_writable("lib/link.ex")
    assert {:error, _} = Source.write("lib/escape/x.ex", "x")
    refute File.exists?(Path.join(outside, "x.ex"))
    File.rm_rf!(outside)
  end

  test "write returns a diff", %{lib: lib} do
    path = "lib/pyro/components/button.ex"
    old = File.read!(Path.join(lib, path))
    new = String.replace(old, "Triggers an action.", "Runs an action.")

    assert {:ok, %{path: ^path, diff: diff, created?: false}} = Source.write(path, new)
    assert diff =~ ~s(-    description "Triggers an action.")
    assert diff =~ ~s(+    description "Runs an action.")
    assert File.read!(Path.join(lib, path)) == new
  end

  test "read stays inside the library" do
    assert {:ok, _} = Source.read("lib/pyro/components/button.ex")
    assert {:error, {:outside_library, _}} = Source.read("../../../../etc/passwd")
  end
end
