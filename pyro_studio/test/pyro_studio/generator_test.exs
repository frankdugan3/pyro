defmodule Pyro.Studio.GeneratorTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Generator

  describe "parse_output/1" do
    test "takes the last JSON line after compiler noise" do
      output = """
      Compiling 3 files (.ex)
      warning: something
      {"status":"error","written":[],"diagnostics":[]}
      {"status":"ok","written":["pyro-button.js"],"unchanged":[],"components":[],"diagnostics":[{"severity":"warning","why":"w"}]}
      """

      result = Generator.parse_output(output)
      assert result["status"] == "ok"
      assert result["written"] == ["pyro-button.js"]
      assert [d] = result["diagnostics"]
      assert d["message"] == "w"
      assert d["suggestions"] == []
    end

    test "fills missing keys" do
      result = Generator.parse_output(~s({"status":"ok"}))

      assert %{"written" => [], "unchanged" => [], "components" => [], "diagnostics" => []} =
               result
    end

    test "output without a JSON result becomes a failure diagnostic" do
      result = Generator.parse_output("** (Mix) The task \"pyro.gen\" could not be found\n")
      assert result["status"] == "error"
      assert [%{"code" => "generator_failed", "message" => message}] = result["diagnostics"]
      assert message =~ "could not be found"
    end

    test "ignores JSON lines that are not results" do
      result = Generator.parse_output(~s({"status":"ok"}\n{"other":1}\n))
      assert result["status"] == "ok"
    end
  end

  describe "execute/1" do
    test "runs the command in the library directory with MIX_ENV=dev" do
      result = Generator.execute(command: {Fixtures.fake_mix(), ["ok"]})
      assert result["status"] == "ok"
      assert result["exit_status"] == 0
      assert result["output"] =~ "cwd=#{Pyro.Studio.library_path()}"
      assert result["output"] =~ "mix_env=dev"
      assert result["output"] =~ "Compiling 2 files"
      assert length(result["components"]) == 2
    end

    test "parses an error result and keeps the exit status" do
      result = Generator.execute(command: {Fixtures.fake_mix(), ["error"]})
      assert result["status"] == "error"
      assert result["exit_status"] == 1
      assert [%{"code" => "unknown_prop", "line" => 12}] = result["diagnostics"]
    end

    test "reports output without a result" do
      result = Generator.execute(command: {Fixtures.fake_mix(), ["garbage"]})
      assert [%{"code" => "generator_failed"}] = result["diagnostics"]
    end

    test "times out" do
      result = Generator.execute(command: {Fixtures.fake_mix(), ["sleep"]}, timeout: 200)
      assert [%{"why" => why}] = result["diagnostics"]
      assert why =~ "timed out"
    end

    test "reports a missing library" do
      result =
        Generator.execute(
          library_path: "/nonexistent/pyro",
          command: {Fixtures.fake_mix(), ["ok"]}
        )

      assert [%{"why" => "library not found" <> _}] = result["diagnostics"]
    end
  end

  describe "server" do
    test "run/0 stores the result and broadcasts it" do
      Generator.subscribe()
      result = Generator.run()
      assert result["status"] == "ok"
      assert_receive {:generated, ^result, affected}
      assert MapSet.member?(affected, "pyro-button")
      assert Generator.latest() == result
    end

    test "a failed run without components keeps the last component list" do
      {:ok, pid} = Generator.start_link(name: :gen_test)
      ok = Generator.run(:gen_test)
      assert length(ok["components"]) == 2

      Fixtures.put_env(:generator_command, {Fixtures.fake_mix(), ["garbage"]})
      failed = Generator.run(:gen_test)
      assert failed["status"] == "error"
      assert failed["components"] == ok["components"]
      GenServer.stop(pid)
    end
  end

  describe "affected/2" do
    @components [
      %{"module" => "Pyro.Components.Button", "tag" => "pyro-button"},
      %{"module" => "Pyro.Components.LinkButton", "tag" => "pyro-link-button"},
      %{"module" => "Pyro.Components.Icon", "tag" => "pyro-icon"}
    ]

    test "shared files affect every component" do
      for path <- ~w(css/tokens.css css/components.css css/icons.css solid/src/index.ts) do
        result = %{"written" => ["docs/button.md", path], "components" => @components}
        assert Generator.affected(nil, result) == :all, path
      end
    end

    test "the files of one component affect its tag" do
      result = %{
        "components" => @components,
        "written" => [
          "live/lib/pyro/components/live/link_button.ex",
          "solid/src/link-button.tsx",
          "solid/src/icon.helpers.ts",
          "live/test/button_test.exs",
          "exdoc/icon.md",
          "stories.json",
          "docs/README.md",
          "design/tokens.dtcg.json"
        ]
      }

      assert Generator.affected(nil, result) ==
               MapSet.new(~w(pyro-link-button pyro-button pyro-icon))
    end

    test "removed files count like written ones" do
      assert Generator.affected(nil, %{
               "written" => [],
               "removed" => ["docs/button.md"],
               "components" => @components
             }) ==
               MapSet.new(["pyro-button"])

      assert Generator.affected(nil, %{"written" => [], "removed" => ["css/tokens.css"]}) == :all
    end

    test "a file of no known component affects nothing" do
      assert Generator.affected(nil, %{
               "written" => ["solid/src/old.tsx", "npm/pyro-a.js"],
               "components" => @components
             }) ==
               MapSet.new()
    end
  end

  test "parse_output/1 defaults removed to an empty list" do
    assert %{"removed" => []} = Generator.parse_output(~s({"status":"ok"}))
  end

  test "status_for/2 and diagnostics_for/2" do
    result =
      Generator.parse_output(File.read!(Path.join(Fixtures.fixtures_path(), "gen_error.json")))

    button = %{
      "tag" => "pyro-button",
      "module" => "Pyro.Components.Button",
      "source" => "lib/pyro/components/button.ex"
    }

    assert Generator.status_for(result, button) == "error"
    assert [%{"code" => "unknown_prop"}] = Generator.diagnostics_for(result, button)
    assert Generator.status_for(nil, button) == "unknown"
  end
end
