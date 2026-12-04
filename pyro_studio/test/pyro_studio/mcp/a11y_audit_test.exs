defmodule Pyro.Studio.MCP.A11yAuditTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.FakeAgent
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.MCP.Tools

  defp json({:ok, [{:json, data}]}), do: data |> Jason.encode!() |> Jason.decode!()

  setup do
    {:ok, agent: FakeAgent.start()}
  end

  test "audits one cell and sends the axe-core URL with the cell options" do
    result = Tools.a11y_audit(%{component: "button", theme: "light", state: "hover"})

    assert %{
             "component" => "button",
             "story" => "default",
             "cell" => "default",
             "theme" => "light",
             "state" => "hover",
             "audit" => %{
               "axe_version" => "4.14.0",
               "passed" => true,
               "violations" => [],
               "counts" => %{"violations" => 0, "passes" => 20}
             }
           } = json(result)

    assert_receive {:capture_request, request}

    assert %{
             "kind" => "a11y",
             "script" => "/vendor/axe-core/axe.min.js?v=4.14.0",
             "tag" => "pyro-button",
             "state" => "hover"
           } = request
  end

  test "bounds the violations: 10 nodes per rule and 300 characters of html" do
    data =
      json(Tools.a11y_audit(%{component: "button", story: "matrix", cell: "confirm-dark-rest"}))

    audit = data["audit"]

    assert audit["passed"] == false
    assert audit["counts"]["violations"] == 1
    assert audit["counts"]["violation_nodes"] == 12

    assert [%{"id" => "color-contrast", "impact" => "serious", "node_count" => 12} = rule] =
             audit["violations"]

    assert rule["helpUrl"] =~ "color-contrast"
    assert length(rule["nodes"]) == 10

    assert [%{"target" => [["pyro-button", "button"]], "html" => html, "failureSummary" => _} | _] =
             rule["nodes"]

    assert String.length(html) == 300
    assert String.ends_with?(html, "…")
  end

  test "needs a component unless all is true" do
    assert Tools.a11y_audit(%{}) == {:error, "missing argument: component"}
    assert {:error, "component not found: nope"} = Tools.a11y_audit(%{component: "nope"})
  end

  test "works with capture off, like snapshot", %{agent: agent} do
    FakeAgent.stop(agent)
    FakeAgent.start(status: "off")
    assert {:ok, _} = Tools.a11y_audit(%{component: "button"})
  end

  test "without a Studio page it says how to open one", %{agent: agent} do
    FakeAgent.stop(agent)

    assert {:error, message} = Tools.a11y_audit(%{component: "button"})
    assert message =~ "Open Studio at #{Pyro.Studio.studio_url()}"

    assert {:error, message} = Tools.a11y_audit(%{all: true})
    assert message =~ "Open Studio at #{Pyro.Studio.studio_url()}"
  end

  test "a missing axe-core package is a clear error and sends no request" do
    Fixtures.put_env(:axe_dir, Path.join(System.tmp_dir!(), "pyro-no-axe"))

    assert {:error, message} = Tools.a11y_audit(%{component: "button"})
    assert message =~ "axe-core is not installed"
    assert message =~ "mix pyro.npm.install"
    refute_received {:capture_request, _}
  end

  test "all: true audits every cell of a component and groups by rule" do
    data = json(Tools.a11y_audit(%{component: "button", all: true}))

    assert %{
             "scope" => %{"component" => "button"},
             "axe_version" => "4.14.0",
             "cells_audited" => 3,
             "cells_clean" => 2,
             "cells_with_violations" => 1,
             "incomplete" => []
           } = data

    assert [rule] = data["rules"]

    assert %{
             "id" => "color-contrast",
             "cell_count" => 1,
             "cells" => ["button/matrix/confirm-dark-rest"],
             "nodes" => 12,
             "example" => %{"cell" => "button/matrix/confirm-dark-rest", "target" => _}
           } = rule

    refute Map.has_key?(data, "skipped")
    refute Map.has_key?(data, "errors")
  end

  test "all: true with a story, a theme override, and the whole library" do
    data =
      json(Tools.a11y_audit(%{component: "button", story: "matrix", all: true, theme: "dark"}))

    assert data["cells_audited"] == 2
    assert data["cells_with_violations"] == 2

    data = json(Tools.a11y_audit(%{all: true}))
    assert data["scope"]["component"] == "(library)"
    assert data["cells_audited"] == 4
  end

  test "all: true stops at the limit and lists what it skipped" do
    data = json(Tools.a11y_audit(%{all: true, limit: 2}))
    assert data["cells_audited"] == 2

    assert [%{"count" => 2, "reason" => reason, "cells" => cells}] = data["skipped"]
    assert reason =~ "the limit is 2 cells"
    assert cells == ["button/matrix/confirm-dark-rest", "badge/default/default"]
  end

  test "all: true stops at the time budget" do
    Fixtures.put_env(:a11y_budget, -1)
    assert {:error, message} = Tools.a11y_audit(%{all: true})
    assert message =~ "took longer than -1 ms"
  end

  test "all: true reports cells that fail in the browser and goes on", %{agent: agent} do
    FakeAgent.stop(agent)
    FakeAgent.start(mode: :error)

    data = json(Tools.a11y_audit(%{component: "button", all: true}))
    assert data["cells_audited"] == 0
    assert [%{"cell" => "button/default/default", "error" => error} | _] = data["errors"]
    assert length(data["errors"]) == 3
    assert error =~ "Capture failed in the browser"
  end

  test "format_audit accepts partial or odd uploads" do
    assert %{
             axe_version: nil,
             passed: true,
             counts: %{violations: 0, violation_nodes: 0, incomplete: 0},
             violations: [],
             incomplete: []
           } = Tools.format_audit(%{"violations" => "nope", "incomplete" => [1, nil]})

    assert %{violations: [%{id: "x", node_count: 0, nodes: [], impact: nil}]} =
             Tools.format_audit(%{"violations" => [%{"id" => "x"}]})
  end
end
