defmodule Pyro.Studio.AnnotationsTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.Agent
  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.FakeACPAgent
  alias Pyro.Studio.Fixtures

  setup do
    Annotations.subscribe()

    # Leave nothing open, and no agent, for other tests.
    on_exit(fn ->
      for a <- Annotations.list(), Annotation.open?(a), do: Annotations.dismiss(a.id, "test over")
      Application.put_env(:pyro_studio, :agent, [])
      Agent.reset()
    end)

    :ok
  end

  defp with_agent do
    fake = FakeACPAgent.start()

    Application.put_env(:pyro_studio, :agent,
      command: ["fake-agent"],
      client_opts: fake[:client_opts]
    )
  end

  test "with an agent, a new annotation goes to it with its meta, and its answer resolves it" do
    with_agent()
    png = Fixtures.png(96, 48)

    assert {:ok, %Annotation{id: id, request_id: rid} = a} =
             Annotations.create(Fixtures.annotation_params(), png)

    assert a.delivery == "queued"
    assert a.image == %{"width" => 96, "height" => 48, "bytes" => byte_size(png)}

    assert_receive {:fake_agent_prompt, prompt}, 5_000
    assert prompt =~ ~s(kind="annotate" request_id="#{rid}")
    assert prompt =~ ~s(annotation_id="#{id}")
    assert prompt =~ ~s(story="#{a.story}")
    assert prompt =~ "> Make the corners rounder."
    assert prompt =~ ~s|get_annotation("#{id}")|
    assert {:ok, ^png} = Annotations.image(id)

    assert_receive {:annotation, %Annotation{id: ^id, delivery: "sent"}}, 5_000

    assert_receive {:annotation, %Annotation{id: ^id, status: :resolved, closed_by: "agent"} = a},
                   5_000

    assert List.last(a.thread)["text"] == "Done."
  end

  test "without an agent, an annotation is saved and not delivered" do
    Application.put_env(:pyro_studio, :agent, [])

    assert {:ok, %Annotation{delivery: nil, request_id: nil}} =
             Annotations.create(Fixtures.annotation_params())
  end

  test "dismissing a queued annotation cancels its request; reopening sends it again" do
    with_agent()
    # The agent is busy, so the annotation waits in the queue.
    {:ok, busy} = Agent.ask(:ask, "[hang]")
    {:ok, %{id: id, request_id: rid}} = Annotations.create(Fixtures.annotation_params())

    assert {:ok, %Annotation{status: :dismissed, delivery: nil}} =
             Annotations.dismiss(id, "not needed")

    assert {:error, {:invalid_transition, :dismissed, :dismiss}} = Annotations.dismiss(id, "x")
    assert Enum.find(Agent.state().requests, &(&1.id == rid)).status == "cancelled"

    assert {:ok, %Annotation{status: :pending, delivery: "queued", request_id: new_rid}} =
             Annotations.reopen(id)

    assert new_rid != rid
    :ok = Agent.cancel(busy)

    assert_receive {:fake_agent_prompt, first}, 5_000
    assert first =~ "[hang]"
    assert_receive {:fake_agent_prompt, prompt}, 5_000
    assert prompt =~ ~s(request_id="#{new_rid}")
    assert prompt =~ "The developer reopened this annotation."
    assert {:error, {:invalid_transition, :pending, :reopen}} = Annotations.reopen(id)
    assert {:error, :not_found} = Annotations.reopen("ann_nope")
  end

  test "annotations survive a restart" do
    Application.put_env(:pyro_studio, :agent, [])
    png = Fixtures.png(8, 8)
    {:ok, a} = Annotations.create(Fixtures.annotation_params(), png)

    assert [%{id: id}] =
             Annotations.list(component: "pyro-button", status: :pending) |> Enum.take(1)

    assert id == a.id

    :ok = Supervisor.terminate_child(Pyro.Studio.Supervisor, Annotations)
    {:ok, _} = Supervisor.restart_child(Pyro.Studio.Supervisor, Annotations)

    assert Annotations.get(a.id) == a
    assert {:ok, ^png} = Annotations.image(a.id)
    assert Annotations.list(component: "badge") |> Enum.all?(&(&1.component == "badge"))
  end
end
