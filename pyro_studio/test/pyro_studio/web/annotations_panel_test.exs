defmodule Pyro.Studio.Web.AnnotationsPanelTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.Agent
  alias Pyro.Studio.FakeACPAgent
  alias Pyro.Studio.Fixtures

  setup do
    on_exit(fn ->
      for a <- Annotations.list(), Annotation.open?(a), do: Annotations.dismiss(a.id, "test over")
      FakeACPAgent.unconfigure()
    end)

    :ok
  end

  # Agent replies and deliveries reach the store as casts, so the view
  # updates a moment later.
  defp eventually(fun, tries \\ 100) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("the view did not update")
      true -> Process.sleep(10) && eventually(fun, tries - 1)
    end
  end

  test "the toolbar has the annotate key and every hook it needs", %{conn: conn} do
    {:ok, view, html} = live(conn, "/")
    assert has_element?(view, "select#annotate-key[phx-hook=AnnotateKey][phx-update=ignore]")
    assert has_element?(view, "#annotate-key option[value=alt]")
    assert has_element?(view, "#annotate-key option[value=shift-alt]")
    assert has_element?(view, "#annotate-key option[value=meta]")
    assert html =~ ~s(id="annotations-panel")

    for path <- ~w(/studio/annotate.js /studio/annotate-core.js) do
      assert build_conn() |> get(path) |> response(200), path
    end
  end

  test "lists the component's annotations live, with Dismiss and Reopen", %{conn: conn} do
    # The agent is busy at first, so the annotation waits in its queue.
    FakeACPAgent.configure()
    {:ok, busy} = Agent.ask(:ask, "[hang]")
    {:ok, view, _html} = live(conn, "/?c=button")
    assert_push_event(view, "studio:annotations", %{component: "button", annotations: []})

    {:ok, a} = Annotations.create(Fixtures.annotation_params())
    assert has_element?(view, "#annotation-#{a.id}.pending", "Make the corners rounder.")
    assert has_element?(view, "#annotation-#{a.id} .annotation-queued", "queued")

    assert has_element?(
             view,
             "#annotation-#{a.id} .annotation-path",
             "pyro-button › ::part(base)"
           )

    id = a.id

    assert_push_event(view, "studio:annotations", %{
      component: "button",
      annotations: [%{id: ^id, number: _, status: "pending", delivery: "queued", anchor: %{}}]
    })

    # The agent is free: the annotation goes out, and its answer resolves it.
    :ok = Agent.cancel(busy)
    eventually(fn -> not has_element?(view, "#annotation-#{id} .annotation-queued") end)
    eventually(fn -> has_element?(view, "#annotation-#{id}.resolved", "Done.") end)

    view |> element("#annotation-#{id} button", "Reopen") |> render_click()
    eventually(fn -> has_element?(view, "#annotation-#{id}.resolved") end)
    assert Enum.count(Agent.state().requests, &(&1.annotation_id == id)) == 2

    # Busy again: the reopened annotation waits, and Dismiss withdraws it.
    {:ok, busy} = Agent.ask(:ask, "[hang]")
    view |> element("#annotation-#{id} button", "Reopen") |> render_click()
    view |> element("#annotation-#{id} button", "Dismiss") |> render_click()
    :ok = Agent.cancel(busy)
    assert has_element?(view, "#annotation-#{id}.dismissed")
    assert %Annotation{status: :dismissed, closed_by: "developer"} = Annotations.get(id)
    assert_push_event(view, "studio:annotations", %{annotations: []})
  end

  test "other components' annotations stay out of the list", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/?c=badge")
    {:ok, a} = Annotations.create(Fixtures.annotation_params())
    refute has_element?(view, "#annotation-#{a.id}")
  end

  test "Clear closed deletes the closed annotations and keeps the open ones", %{conn: conn} do
    {:ok, open} = Annotations.create(Fixtures.annotation_params())
    {:ok, closed} = Annotations.create(Fixtures.annotation_params(), Fixtures.png(8, 8))
    {:ok, _} = Annotations.dismiss(closed.id, "no change needed")

    {:ok, view, _html} = live(conn, "/?c=button")
    assert has_element?(view, "#annotation-#{closed.id}")
    assert has_element?(view, "#annotations-clear[data-confirm]")

    view |> element("#annotations-clear") |> render_click()

    refute has_element?(view, "#annotation-#{closed.id}")
    assert has_element?(view, "#annotation-#{open.id}")
    assert Annotations.get(closed.id) == nil
    assert :error = Annotations.image(closed.id)
    refute has_element?(view, "#annotations-clear")
  end
end
