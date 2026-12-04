defmodule Pyro.Studio.MCP.AnnotationToolsTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.MCP
  alias Pyro.Studio.MCP.Tools

  setup do
    on_exit(fn ->
      for a <- Annotations.list(), Annotation.open?(a), do: Annotations.dismiss(a.id, "test over")
    end)

    :ok
  end

  test "get_annotation returns the JSON context and the PNG as an image block" do
    png = Fixtures.png(30, 12)
    {:ok, a} = Annotations.create(Fixtures.annotation_params(), png)

    assert {:ok, result, _} = MCP.Server.handle_call_tool("get_annotation", %{"id" => a.id}, %{})
    refute Map.has_key?(result, :isError)

    assert %{
             content: [
               %{type: "text", text: json},
               %{type: "text"},
               %{type: "image", mimeType: "image/png", data: data}
             ]
           } = result

    assert Base.decode64!(data) == png

    assert %{
             "id" => id,
             "status" => "pending",
             "comment" => "Make the corners rounder.",
             "file" => "pyro_components/lib/pyro/components/button.ex",
             "elements" => [%{"path" => "pyro-button › ::part(base)"}],
             "anchor" => %{"frac" => %{"x" => 0.3}}
           } = Jason.decode!(json)

    assert id == a.id

    {:ok, plain} = Annotations.create(Fixtures.annotation_params())
    assert {:ok, contents} = Tools.get_annotation(%{id: plain.id})
    refute Enum.any?(contents, &match?({:image, _}, &1))
    assert {:error, "annotation not found: nope"} = Tools.get_annotation(%{id: "nope"})
    assert {:error, "missing argument: id"} = Tools.get_annotation(%{})
  end

  test "list_annotations filters by component and status" do
    {:ok, a} = Annotations.create(Fixtures.annotation_params())

    {:ok, b} =
      Annotations.create(
        Fixtures.annotation_params(%{"component" => "badge", "comment" => "Smaller."})
      )

    assert {:ok, [{:json, list}]} = Tools.list_annotations(%{component: "pyro-button"})
    ids = Enum.map(list, & &1.id)
    assert a.id in ids
    refute b.id in ids

    assert {:ok, [{:json, [%{id: id, comment: "Smaller.", status: :pending}]}]} =
             Tools.list_annotations(%{component: "Pyro.Components.Badge", status: "pending"})

    assert id == b.id
    assert {:error, "status must be" <> _} = Tools.list_annotations(%{status: "open"})
  end

  test "resolve_annotation and dismiss_annotation are guarded" do
    {:ok, a} = Annotations.create(Fixtures.annotation_params())

    assert {:ok, [{:text, "Annotation #" <> rest}]} =
             Tools.resolve_annotation(%{id: a.id, summary: "Radius is 8px now."})

    assert rest =~ "is now resolved."

    assert %Annotation{status: :resolved, closed_by: "agent", thread: [%{"text" => text}]} =
             Annotations.get(a.id)

    assert text == "Resolved: Radius is 8px now."

    assert {:error, "The annotation is resolved; only pending or acknowledged ones can change."} =
             Tools.dismiss_annotation(%{id: a.id, reason: "x"})

    {:ok, b} = Annotations.create(Fixtures.annotation_params())
    assert {:error, "missing argument: reason"} = Tools.dismiss_annotation(%{id: b.id})

    assert {:ok, result, _} =
             MCP.Server.handle_call_tool(
               "dismiss_annotation",
               %{"id" => b.id, "reason" => "Works as designed."},
               %{}
             )

    refute Map.has_key?(result, :isError)
    assert %Annotation{status: :dismissed} = Annotations.get(b.id)
  end
end
