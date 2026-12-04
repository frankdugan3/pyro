defmodule Pyro.Studio.AnnotationTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations.Files
  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Library

  defp build(overrides \\ %{}) do
    {:ok, a} = Annotation.new(Fixtures.annotation_params(overrides), Library.stories())
    %{a | id: "ann_test#{System.unique_integer([:positive])}", number: 1}
  end

  describe "new/2" do
    test "fills the component context from stories.json" do
      a = build()
      assert a.status == :pending
      assert a.tag == "pyro-button"
      assert a.module == "Pyro.Components.Button"
      assert a.file == "pyro_components/lib/pyro/components/button.ex"

      assert {a.story, a.cell, a.theme, a.state, a.width} ==
               {"default", "default", "light", "rest", 800}

      assert a.rect == %{"x" => 16, "y" => 16, "width" => 80, "height" => 32}
      assert [%{"path" => "pyro-button › ::part(base)"}] = a.elements
    end

    test "rejects a missing comment and unknown cells" do
      stories = Library.stories()
      p = Fixtures.annotation_params()
      assert {:error, "comment is missing"} = Annotation.new(%{p | "comment" => "  "}, stories)
      assert {:error, "comment is missing"} = Annotation.new(Map.delete(p, "comment"), stories)
      assert {:error, "component not found"} = Annotation.new(%{p | "component" => "x"}, stories)
      assert {:error, "cell not found"} = Annotation.new(%{p | "cell" => "nope"}, stories)
      assert {:error, _} = Annotation.new("text", stories)
    end

    test "bounds untrusted input" do
      long = String.duplicate("x", 10_000)

      elements =
        for i <- 1..30,
            do: %{
              "path" => "p#{i}",
              "text" => long,
              "deep" => %{"a" => %{"b" => %{"c" => %{"d" => %{"e" => %{"f" => %{"g" => 1}}}}}}}
            }

      a =
        build(%{
          "comment" => long,
          "elements" => elements,
          "nearby_text" => long,
          "rect" => %{"x" => "1"},
          "kind" => "bogus"
        })

      assert String.length(a.comment) == 4_000
      assert length(a.elements) == 12
      assert String.length(hd(a.elements)["text"]) == 500
      assert get_in(hd(a.elements), ~w(deep a b c d e f)) == nil
      assert String.length(a.nearby_text) == 1_000
      assert a.rect == nil
      assert a.kind == "element"
    end
  end

  describe "transitions" do
    test "pending -> acknowledged -> resolved, and reopen" do
      a = build()
      assert {:ok, a} = Annotation.transition(a, :acknowledge)
      assert a.status == :acknowledged
      assert {:ok, a} = Annotation.transition(a, :resolve, :agent)
      assert {a.status, a.closed_by} == {:resolved, "agent"}
      assert a.closed_at

      assert {:error, {:invalid_transition, :resolved, :dismiss}} =
               Annotation.transition(a, :dismiss)

      assert {:error, {:invalid_transition, :resolved, :acknowledge}} =
               Annotation.transition(a, :acknowledge)

      assert {:ok, a} = Annotation.transition(a, :reopen)
      assert {a.status, a.closed_at, a.closed_by} == {:pending, nil, nil}

      assert {:error, {:invalid_transition, :pending, :reopen}} =
               Annotation.transition(a, :reopen)

      assert {:ok, %{status: :dismissed}} = Annotation.transition(a, :dismiss, :developer)
      assert {:error, {:unknown_event, :explode}} = Annotation.transition(a, :explode)
    end

    test "replies map onto status and thread" do
      a = build()
      a = Annotation.apply_reply(a, %{text: "Looking.", status: "working"})
      assert {a.status, a.question} == {:acknowledged, false}

      a = Annotation.apply_reply(a, %{text: "Which radius?", status: "question"})
      assert {a.status, a.question} == {:acknowledged, true}

      a = Annotation.apply_reply(a, %{text: "Using 8px.", status: "working"})
      assert a.question == false

      a = Annotation.apply_reply(a, %{text: "Done.", status: "done"})
      assert {a.status, a.closed_by} == {:resolved, "agent"}

      # A late reply joins the thread but does not reopen.
      a = Annotation.apply_reply(a, %{text: "One more thing.", status: "working"})
      assert a.status == :resolved

      assert Enum.map(a.thread, &{&1["role"], &1["status"]}) == [
               {"agent", "working"},
               {"agent", "question"},
               {"agent", "working"},
               {"agent", "done"},
               {"agent", "working"}
             ]
    end
  end

  test "summary is what Claude reads first" do
    a = %{build() | id: "ann_abc123", number: 3, image: %{"width" => 96, "height" => 48}}
    text = Annotation.summary(a)

    assert text =~
             "Annotation #3 on Pyro.Components.Button (`<pyro-button>`, source pyro_components/lib/pyro/components/button.ex)."

    assert text =~
             ~s|Story "default", cell "default" (theme light, state rest, preview 800px wide).|

    assert text =~ "> Make the corners rounder."
    assert text =~ "Selection: element at 16,16 80x32 (iframe CSS px). Image attached."
    assert text =~ ~s|1. pyro-button › ::part(base) (host <pyro-button intent="action">)|

    assert text =~
             "display inline-flex; padding 6px 12px; border-radius 4px; background-color rgb(37, 99, 235)"

    refute text =~ "margin 0px"
    assert text =~ "vars: --_radius: 4px"
    assert text =~ ~s|Call get_annotation("ann_abc123") for the full context and the image.|
  end

  describe "files" do
    setup do
      dir = Path.join(System.tmp_dir!(), "pyro-ann-files-#{System.unique_integer([:positive])}")
      on_exit(fn -> File.rm_rf(dir) end)
      %{dir: dir}
    end

    test "round-trips annotations and images", %{dir: dir} do
      a = build() |> Annotation.add_message("agent", "On it.", "working")
      {:ok, a} = Annotation.transition(a, :acknowledge)
      :ok = Files.save(dir, a)
      png = Fixtures.png(4, 4)
      :ok = Files.save_image(dir, a.id, png)
      File.write!(Path.join(dir, "broken.json"), "{")

      File.write!(
        Path.join(dir, "ann_other.json"),
        Jason.encode!(%{"id" => "ann_x", "status" => "pending"})
      )

      assert [loaded] = Files.load(dir)
      assert loaded == a
      assert {:ok, ^png} = Files.read_image(dir, a.id)
      assert {:error, _} = Files.read_image(dir, "../etc/passwd")
      refute Files.valid_id?("../x")
    end

    test "retention drops old and surplus closed annotations, never open ones", %{dir: dir} do
      now = ~U[2026-11-07 12:00:00Z]
      iso = &DateTime.to_iso8601(DateTime.add(now, -&1, :day))

      open = %{build() | updated_at: iso.(30)}
      old = %{build() | status: :resolved, closed_at: iso.(10)}
      recent = %{build() | status: :dismissed, closed_at: iso.(1)}
      newer = %{build() | status: :resolved, closed_at: iso.(0)}

      for a <- [open, old, recent, newer], do: :ok = Files.save(dir, a)
      :ok = Files.save_image(dir, old.id, Fixtures.png(2, 2))

      kept = Files.prune(dir, [open, old, recent, newer], now, 7 * 86_400, 1)
      assert Enum.map(kept, & &1.id) |> Enum.sort() == Enum.sort([open.id, newer.id])
      assert Enum.map(Files.load(dir), & &1.id) |> Enum.sort() == Enum.sort([open.id, newer.id])
      refute File.exists?(Path.join(dir, old.id <> ".png"))
    end
  end
end
