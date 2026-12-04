defmodule Pyro.Studio.Web.NewComponentTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.FakeACPAgent
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Generator

  setup do
    script = Path.join(Fixtures.fixtures_path(), "bin/fake_scaffold")
    Application.put_env(:pyro_studio, :scaffold_command, {script, []})
    on_exit(fn -> Application.delete_env(:pyro_studio, :scaffold_command) end)
  end

  defp gen_ok,
    do: Generator.parse_output(File.read!(Path.join(Fixtures.fixtures_path(), "gen_ok.json")))

  defp open(conn) do
    {:ok, view, _html} = live(conn, "/")
    view |> element("#new-component-open") |> render_click()
    view
  end

  test "the dialog prefills the library namespace and lists components to copy", %{conn: conn} do
    view = open(conn)
    assert has_element?(view, "#new-component-form")

    assert has_element?(
             view,
             ~s(#new-component-form select[name="component[from]"] option[value=""]),
             "Blank template"
           )

    assert has_element?(view, "#new-component-prompt")

    html = render(view)
    [_, prefill] = Regex.run(~r/name="component\[module\]"[^>]*value="([^"]*)"/, html)
    assert String.ends_with?(prefill, ".")

    view |> element("#new-component button", "Cancel") |> render_click()
    refute has_element?(view, "#new-component-form")
  end

  test "invalid input shows an error and runs nothing", %{conn: conn} do
    view = open(conn)
    view |> form("#new-component-form", component: %{module: "card"}) |> render_submit()
    assert has_element?(view, "#new-component-error", "Enter a module name")
  end

  test "a failed task shows its issues in the dialog", %{conn: conn} do
    view = open(conn)

    view
    |> form("#new-component-form", component: %{module: "Pyro.Components.Taken"})
    |> render_submit()

    assert render_async(view) =~ "Pyro.Components.Taken already exists."
    assert has_element?(view, "#new-component-form")
  end

  test "create runs the task, then sends the prompt to the agent after generation", %{conn: conn} do
    FakeACPAgent.configure()
    on_exit(&FakeACPAgent.unconfigure/0)

    view = open(conn)

    view
    |> form("#new-component-form",
      component: %{
        module: "Pyro.Components.Card",
        description: "A box.",
        prompt: "Add a header slot."
      }
    )
    |> render_submit()

    render_async(view)
    refute has_element?(view, "#new-component-form")

    # Nothing goes to the agent until the generator reports.
    refute_received {:fake_agent_prompt, _}

    send(view.pid, {:generated, gen_ok(), MapSet.new()})
    _ = render(view)

    assert_receive {:fake_agent_prompt, content}, 5_000
    assert content =~ ~s(kind="create")
    assert content =~ ~s(component="Pyro.Components.Card")
    assert content =~ ~s(file="pyro_components/lib/pyro/components/card.ex")
    assert content =~ "Studio just created the Pyro component Pyro.Components.Card"
    assert content =~ "Add a header slot."
    assert_patched(view, "/?c=card")
  end

  test "create without a prompt sends nothing to the agent", %{conn: conn} do
    FakeACPAgent.configure()
    on_exit(&FakeACPAgent.unconfigure/0)

    view = open(conn)

    view
    |> form("#new-component-form", component: %{module: "Pyro.Components.Plain"})
    |> render_submit()

    render_async(view)
    send(view.pid, {:generated, gen_ok(), MapSet.new()})
    _ = render(view)

    refute_received {:fake_agent_prompt, _}
    assert_patched(view, "/?c=plain")
  end
end
