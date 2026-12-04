defmodule Mix.Tasks.Pyro.Ts.BuildTest do
  # Mix.shell/1 is global.
  use ExUnit.Case, async: false

  alias Mix.Tasks.Pyro.Ts.Build

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    dir = Path.join(System.tmp_dir!(), "pyro-ts-build-#{System.unique_integer([:positive])}")
    src = Path.join(dir, "src")
    File.mkdir_p!(Path.join(src, "lib"))

    File.write!(Path.join(src, "app.ts"), """
    import { double } from "./lib/math.js";
    export const answer: number = double(21);
    """)

    File.write!(Path.join(src, "lib/math.ts"), """
    export function double(n: number): number {
      return n * 2;
    }
    """)

    on_exit(fn ->
      Mix.shell(shell)
      File.rm_rf!(dir)
    end)

    %{dir: dir, src: src, out: Path.join(dir, "out")}
  end

  defp entries(src), do: [Path.join(src, "app.ts"), Path.join(src, "lib/math.ts")]

  test "builds the entry points and keeps their layout", %{src: src, out: out} do
    Build.run(entries(src) ++ ["--outdir", out])

    assert_received {:mix_shell, :info, ["Built 2 entry points into " <> _]}
    app = File.read!(Path.join(out, "app.js"))
    assert app =~ ~S|import { double } from "./lib/math.js";|
    refute app =~ ": number"
    assert File.read!(Path.join(out, "lib/math.js")) =~ "function double(n)"
  end

  test "--check passes on current output and fails on stale or missing output", %{
    src: src,
    out: out
  } do
    Build.run(entries(src) ++ ["--outdir", out])
    Build.run(entries(src) ++ ["--outdir", out, "--check"])
    assert_received {:mix_shell, :info, ["The build output in " <> rest]}
    assert rest =~ "is current."

    File.write!(Path.join(out, "app.js"), "// edited\n")

    error =
      assert_raise Mix.Error, fn -> Build.run(entries(src) ++ ["--outdir", out, "--check"]) end

    assert error.message =~ "Stale build output: #{Path.join(out, "app.js")}"
    refute error.message =~ "math.js"

    File.rm_rf!(out)

    error =
      assert_raise Mix.Error, fn -> Build.run(entries(src) ++ ["--outdir", out, "--check"]) end

    assert error.message =~ "app.js"
    assert error.message =~ "math.js"
    refute File.exists?(out), "--check writes nothing"
  end

  test "requires --outdir and an entry point", %{src: src} do
    assert_raise Mix.Error, "Pass --outdir.", fn -> Build.run([Path.join(src, "app.ts")]) end

    assert_raise Mix.Error, "Pass at least one entry point.", fn ->
      Build.run(["--outdir", "out"])
    end
  end

  test "esbuild_args maps the options" do
    args =
      Build.esbuild_args(["a/x.ts", "a/b/y.ts"], "out",
        bundle: true,
        minify: true,
        external: "lit",
        external: "solid-js"
      )

    assert ["a/x.ts", "a/b/y.ts", "--outdir=out", "--outbase=" <> outbase | _] = args
    assert outbase == Path.expand("a")
    assert "--bundle" in args
    refute "--external:/*" in args
    assert "--external:lit" in args
    assert "--external:solid-js" in args
    assert "--minify" in args
    refute "--watch=forever" in args

    assert "--outbase=src" in Build.esbuild_args(["src/x.ts"], "out", outbase: "src")
    assert "--outbase=a" in Build.esbuild_args(["a/x.ts"], "out", [])
  end
end
