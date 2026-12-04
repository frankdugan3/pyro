defmodule Pyro.Studio.Web.RemoveComponentTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Scaffold

  setup do
    Application.put_env(
      :pyro_studio,
      :remove_command,
      {Path.join(Fixtures.fixtures_path(), "bin/fake_remove"), []}
    )

    on_exit(fn -> Application.delete_env(:pyro_studio, :remove_command) end)
  end

  test "Scaffold.remove runs the task and reports issues" do
    assert :ok = Scaffold.remove("Pyro.Components.Card")

    assert {:error, "* Pyro.Components.Badge is nested in Pyro.Components.Dialog." <> _} =
             Scaffold.remove("Pyro.Components.Badge")

    assert {:error, _} = Scaffold.remove("not a module")
  end

  test "Remove asks first, then removes and goes back to the first component", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/?c=button")
    view |> element("#remove-component-open") |> render_click()
    assert has_element?(view, "#remove-component", "Remove")
    assert render(view) =~ "pyro_components/"

    view |> element("#remove-component button", "Cancel") |> render_click()
    refute has_element?(view, "#remove-component")

    view |> element("#remove-component-open") |> render_click()
    view |> element("#remove-component-confirm") |> render_click()
    render_async(view)
    refute has_element?(view, "#remove-component")
    assert_patched(view, "/")
  end

  test "a refused removal keeps the dialog open with the reason", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/?c=badge")
    # The fake task refuses Badge, as the real one refuses a nested component.
    view |> element("#remove-component-open") |> render_click()

    view |> element("#remove-component-confirm") |> render_click()
    assert render_async(view) =~ "is nested in Pyro.Components.Dialog"
    assert has_element?(view, "#remove-component-error")
  end

  test "every story cell links to its full-size preview, and the sidebar actions sit in their own row",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")

    assert has_element?(
             view,
             ~s(.cell figcaption a[target="_blank"][href^="/preview/button/default/default"]),
             "Open"
           )

    assert has_element?(view, ".sidebar header .sidebar-actions #new-component-open")
  end
end
