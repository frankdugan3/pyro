defmodule Pyro.Studio.SpecsTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.MCP.Tools
  alias Pyro.Studio.Specs

  setup do
    path =
      Path.join(System.tmp_dir!(), "pyro_specs_test_#{System.unique_integer([:positive])}.json")

    Application.put_env(:pyro_studio, :spec_results_path, path)

    on_exit(fn ->
      Application.delete_env(:pyro_studio, :spec_results_path)
      File.rm(path)
    end)

    %{path: path}
  end

  defp result(spec, status, error \\ nil),
    do: %{
      "component" => "dialog",
      "spec" => spec,
      "target" => "elements",
      "status" => status,
      "error" => error
    }

  test "spec_results reads the run that the spec formatter wrote", %{path: path} do
    assert {:error, "No spec results yet." <> _} = Tools.spec_results(%{})

    Specs.write(%{
      "browser" => "Chromium (headless, Playwright)",
      "at" => "2026-11-28T10:00:00Z",
      "results" => [result("a", "pass"), result("b", "fail", "boom")]
    })

    assert File.exists?(path)

    assert {:ok, [{:json, %{browser: "Chromium" <> _, passed: 1, failed: 1, results: [_, _]}}]} =
             Tools.spec_results(%{})

    assert {:ok, [{:json, %{results: [%{"spec" => "b", "error" => "boom"}]}}]} =
             Tools.spec_results(%{failures_only: true})
  end

  test "a broken results file reads as no results", %{path: path} do
    File.write!(path, "{")
    assert Specs.latest() == :none
    assert {:error, "No spec results yet." <> _} = Tools.spec_results(%{})
  end

  test "the formatter writes only the tests with a :spec tag" do
    {:ok, pid} = GenServer.start_link(Pyro.Studio.Spec.Formatter, [])

    test = fn name, tags, state ->
      %ExUnit.Test{name: name, module: __MODULE__, state: state, tags: tags}
    end

    GenServer.cast(pid, {:test_finished, test.(:plain, %{}, nil)})
    spec_tags = %{spec: "opens", target: :elements, spec_component: "dialog"}
    GenServer.cast(pid, {:test_finished, test.(:a, spec_tags, nil)})

    GenServer.cast(
      pid,
      {:test_finished,
       test.(
         :b,
         %{spec_tags | spec: "closes"},
         {:failed, [{:error, %RuntimeError{message: "boom"}, []}]}
       )}
    )

    GenServer.cast(
      pid,
      {:test_finished, test.(:c, %{spec_tags | spec: "skipped"}, {:excluded, "tag"})}
    )

    GenServer.cast(pid, {:suite_finished, %{}})
    :sys.get_state(pid)

    assert {:ok, %{"results" => [closes, opens]}} = Specs.latest()

    assert %{
             "spec" => "closes",
             "status" => "fail",
             "target" => "elements",
             "component" => "dialog"
           } = closes

    assert closes["error"] =~ "boom"
    assert %{"spec" => "opens", "status" => "pass", "error" => nil} = opens
  end
end
