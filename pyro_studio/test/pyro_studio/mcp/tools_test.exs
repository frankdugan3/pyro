defmodule Pyro.Studio.MCP.ToolsTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.FakeAgent
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.MCP.Tools

  defp json(contents) do
    Enum.find_value(contents, fn
      {:json, data} -> data |> Jason.encode!() |> Jason.decode!()
      _ -> nil
    end)
  end

  defp text(contents),
    do:
      Enum.map_join(contents, "\n", fn
        {:text, t} -> t
        _ -> ""
      end)

  defp image(contents),
    do:
      Enum.find_value(contents, fn
        {:image, png} -> png
        _ -> nil
      end)

  setup do
    {:ok, agent: FakeAgent.start()}
  end

  test "list_components" do
    assert {:ok, contents} = Tools.list_components(%{})
    data = json(contents)
    assert data["themes"] == ["light", "dark"]

    assert [
             %{"name" => "button", "tag" => "pyro-button", "stories" => ["default", "matrix"]},
             %{"name" => "badge"}
           ] =
             data["components"]
  end

  test "get_component returns the source and an IR summary" do
    assert {:ok, contents} = Tools.get_component(%{component: "pyro-button"})
    assert text(contents) =~ "prop :intent, :atom"
    data = json(contents)
    assert data["module"] == "Pyro.Components.Button"

    assert [%{"name" => "intent", "attribute" => "data-intent"}] = data["props"]

    assert data["events"] == []
    assert data["slots"] == ["inner_block", "icon"]
    assert data["parts"] == ["base"]

    assert %{
             "live_view" => %{"module" => "Pyro.Components.Live.Button"},
             "solid" => %{"file" => "button"}
           } =
             data["targets"]

    assert [%{"name" => "default", "cells" => ["default"]}, %{"name" => "matrix"}] =
             data["stories"]

    assert data["expectations"] == ["a plain one"]
  end

  test "get_component reports unknown components" do
    assert {:error, "component not found: nope"} = Tools.get_component(%{component: "nope"})
  end

  test "design_tokens searches paths and CSS names with a value per theme" do
    assert {:ok, contents} = Tools.design_tokens(%{query: "neutral"})
    data = json(contents)
    assert data["count"] == 2

    assert %{
             "path" => "color.neutral.base",
             "type" => "color",
             "values" => %{"light" => "#ffffff", "dark" => "#101010"}
           } =
             Enum.find(data["tokens"], &(&1["path"] == "color.neutral.base"))

    assert {:ok, contents} = Tools.design_tokens(%{query: "--radius-container", theme: "dark"})
    assert [%{"values" => %{"dark" => "8px"} = values}] = json(contents)["tokens"]
    assert map_size(values) == 1
  end

  test "validate runs the generator" do
    Fixtures.put_env(:generator_command, {Fixtures.fake_mix(), ["error"]})
    assert {:ok, contents} = Tools.validate(%{})
    assert json(contents)["status"] == "error"
    assert text(contents) =~ "unknown prop :disabld"
  end

  test "screenshot sends the cell's state and theme to the agent and returns its upload" do
    url = Pyro.Studio.studio_url() <> "/preview/button/matrix/action-light-hover?theme=light"

    assert {:ok, contents} =
             Tools.screenshot(%{component: "button", story: "matrix", cell: "action-light-hover"})

    assert is_binary(image(contents))

    assert %{
             "state" => "hover",
             "theme" => "light",
             "width" => 40,
             "height" => 20,
             "console_errors" => [],
             "capture" => %{"crop" => "element", "dpr" => 2, "scale" => "1x"},
             "url" => ^url
           } = json(contents)

    assert_receive {:capture_request, request}

    assert %{
             "kind" => "screenshot",
             "component" => "button",
             "story" => "matrix",
             "cell" => "action-light-hover",
             "tag" => "pyro-button",
             "state" => "hover",
             "theme" => "light",
             "crop" => "host",
             "padding" => 16,
             "width" => 800,
             "scale" => "1x"
           } = request

    assert request["src"] =~
             ~r{^/preview/button/matrix/action-light-hover\?theme=light&capture=\d+$}
  end

  test "screenshot overrides theme, state, part, crop, width and scale" do
    assert {:ok, _} =
             Tools.screenshot(%{
               component: "button",
               theme: "dark",
               state: "active",
               part: "base",
               crop: "part",
               width: 320,
               scale: "native"
             })

    assert_receive {:capture_request, request}
    assert request["src"] =~ "?theme=dark"

    assert %{
             "state" => "active",
             "part" => "base",
             "crop" => "part",
             "width" => 320,
             "scale" => "native"
           } = request
  end

  test "media emulation is not possible natively and returns a note, not an error" do
    assert {:ok, contents} =
             Tools.screenshot(%{component: "button", reduced_motion: true, forced_colors: true})

    assert [motion, forced] = json(contents)["notes"]
    assert motion =~ "unsupported: reduced_motion"
    assert forced =~ "unsupported: forced_colors"
  end

  test "without a Studio page the capture tools say how to enable capture", %{agent: agent} do
    FakeAgent.stop(agent)

    for tool <- [:screenshot, :snapshot, :compare, :accept_baseline, :contact_sheet] do
      assert {:error, message} = apply(Tools, tool, [%{component: "button"}])

      assert message =~ "Open Studio at #{Pyro.Studio.studio_url()} and click Enable capture",
             "#{tool}"
    end
  end

  test "with capture off a screenshot fails, but a snapshot works", %{agent: agent} do
    FakeAgent.stop(agent)
    FakeAgent.start(status: "off")

    assert {:error, message} = Tools.screenshot(%{component: "button"})
    assert message =~ "screen capture is off"
    assert message =~ "click Enable capture"

    assert {:ok, _} = Tools.snapshot(%{component: "button"})
  end

  test "a silent agent times out with a clear error", %{agent: agent} do
    FakeAgent.stop(agent)
    FakeAgent.start(mode: :silent)
    Fixtures.put_env(:capture_timeout, 100)

    assert {:error, message} = Tools.screenshot(%{component: "button"})
    assert message =~ "did not answer within 100 ms"
    assert message =~ "Enable capture"
  end

  test "a browser error comes back as the tool error", %{agent: agent} do
    FakeAgent.stop(agent)
    FakeAgent.start(mode: :error)

    assert {:error, message} = Tools.screenshot(%{component: "button", part: "nope"})
    assert message == ~s(Capture failed in the browser: part "nope" not found)
  end

  test "contact_sheet captures every cell" do
    assert {:ok, contents} = Tools.contact_sheet(%{component: "button", story: "matrix"})
    assert is_binary(image(contents))

    assert [%{"label" => "action / light / hover"}, %{"label" => "confirm / dark / rest"}] =
             json(contents)["legend"]

    assert json(contents)["capture"]["crop"] == "element"

    assert_receive {:capture_request, %{"cell" => "action-light-hover", "state" => "hover"}}
    assert_receive {:capture_request, %{"cell" => "confirm-dark-rest", "theme" => "dark"}}
  end

  test "snapshot returns the page data" do
    assert {:ok, contents} =
             Tools.snapshot(%{component: "button", parts: ["base"], properties: ["color"]})

    assert %{"snapshot" => %{"tag" => "pyro-button", "parts" => %{"base" => _}}} =
             json(contents)

    assert_receive {:capture_request, request}
    assert %{"kind" => "snapshot", "parts" => ["base"], "properties" => ["color"]} = request
  end

  test "accept_baseline then compare" do
    lib = Fixtures.tmp_library()

    assert {:error, message} =
             Tools.compare(%{component: "button", story: "matrix", cell: "confirm-dark-rest"})

    assert message =~ "No baseline"

    assert {:ok, contents} =
             Tools.accept_baseline(%{
               component: "button",
               story: "matrix",
               cell: "confirm-dark-rest"
             })

    assert json(contents)["path"] == "test/snapshots/button/matrix/confirm-dark-rest.png"
    assert File.exists?(Path.join(lib, "test/snapshots/button/matrix/confirm-dark-rest.png"))

    assert {:ok, contents} =
             Tools.compare(%{component: "button", story: "matrix", cell: "confirm-dark-rest"})

    assert json(contents)["changed_pixels"] == 0
    assert is_binary(image(contents))

    # A hover capture differs from the stored rest baseline.
    assert {:ok, contents} =
             Tools.compare(%{
               component: "button",
               story: "matrix",
               cell: "confirm-dark-rest",
               state: "hover"
             })

    assert json(contents)["changed_percent"] == 100.0
  end

  describe "write tools" do
    setup do
      {:ok, lib: Fixtures.tmp_library()}
    end

    test "write_component replaces the source, returns a diff and diagnostics", %{lib: lib} do
      path = Path.join(lib, "lib/pyro/components/button.ex")
      new = String.replace(File.read!(path), "Triggers an action.", "Runs an action.")

      assert {:ok, contents} = Tools.write_component(%{component: "button", source: new})
      assert text(contents) =~ ~s(+    description "Runs an action.")
      assert json(contents)["status"] == "ok"
      assert File.read!(path) == new
    end

    test "write_component refuses paths outside lib", %{lib: lib} do
      for path <- ["mix.exs", "../outside.ex", "lib/../../x.ex", "/tmp/x.ex", "test/x.ex"] do
        assert {:error, message} = Tools.write_component(%{path: path, source: "x"})
        assert message =~ "Refused", path
      end

      refute File.exists?(Path.join(lib, "../outside.ex"))
    end

    test "write_component with then screenshot", %{lib: lib} do
      path = Path.join(lib, "lib/pyro/components/button.ex")

      assert {:ok, contents} =
               Tools.write_component(%{
                 component: "button",
                 source: File.read!(path),
                 then: ["screenshot"]
               })

      assert text(contents) =~ "No changes."
      assert is_binary(image(contents))
    end

    test "edit_component add_prop", %{lib: lib} do
      assert {:ok, contents} =
               Tools.edit_component(%{
                 component: "button",
                 op: "add_prop",
                 name: "size",
                 type: "atom",
                 opts: %{"default" => ":md"}
               })

      assert text(contents) =~ "+    prop :size, :atom, default: :md"
      assert json(contents)["status"] == "ok"

      assert File.read!(Path.join(lib, "lib/pyro/components/button.ex")) =~
               "prop :size, :atom, default: :md"
    end

    test "edit_component set_component_option without validate" do
      assert {:ok, contents} =
               Tools.edit_component(%{
                 component: "button",
                 op: "set_component_option",
                 key: "description",
                 value: "Runs an action.",
                 then: []
               })

      assert text(contents) =~ ~s(+    description "Runs an action.")
      assert json(contents) == nil
    end

    test "edit_component reports bad edits" do
      assert {:error, message} =
               Tools.edit_component(%{
                 component: "button",
                 op: "add_prop",
                 name: "intent",
                 type: "atom"
               })

      assert message =~ "prop_exists"
      assert {:error, _} = Tools.edit_component(%{component: "button", op: "rename_everything"})
    end
  end

  test "component resources" do
    assert {:ok, doc} = Tools.read_resource("pyro://components/button")
    assert doc =~ "# <pyro-button>"
    assert doc =~ "Do not use for navigation."
    assert {:error, _} = Tools.read_resource("pyro://components/nope")
    assert {:error, _} = Tools.read_resource("file:///etc/passwd")
  end

  test "review prompt" do
    assert {:ok, text} = Tools.review_prompt(%{component: "button"})
    assert text =~ "contact_sheet"
    assert text =~ ~s(story "default")
    assert text =~ "Do not edit anything yet."
  end

  test "ste review prompt" do
    assert {:ok, text} = Tools.ste_review_prompt(%{component: "button"})
    assert text =~ "at most 20 words"
    assert text =~ "in order to"
    assert text =~ "# <pyro-button>"
    assert {:error, _} = Tools.ste_review_prompt(%{component: "nope"})
  end

  test "the design guidelines resource" do
    assert {:ok, text} = Tools.read_resource(Tools.guidelines_uri())
    assert text =~ "## Contrast"
  end

  test "run_tests runs the generated tests of a component in the test app" do
    assert {:ok, [{:json, summary}, {:text, output}]} = Tools.run_tests(%{component: "button"})
    assert summary.passed
    assert length(summary.files) == 1
    assert output =~ "mix_env=test"
    assert output =~ "live/test/button_test.exs"
    assert {:error, message} = Tools.run_tests(%{component: "badge"})
    assert message =~ "badge has no generated tests"
  end

  test "flatten_tokens without theme sets" do
    tokens =
      Tools.flatten_tokens(%{"space" => %{"$type" => "dimension", "sm" => %{"$value" => "4px"}}})

    assert [
             %{
               path: "space.sm",
               css: "--space-sm",
               type: "dimension",
               values: %{"default" => "4px"}
             }
           ] = tokens
  end
end
