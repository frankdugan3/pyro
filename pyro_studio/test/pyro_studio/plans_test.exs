defmodule Pyro.Studio.PlansTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Plans

  @moduletag :tmp_dir

  test "list/0 gives the Markdown files with their titles, top-level first" do
    assert [
             %{path: "roadmap.md", title: "Roadmap", dir: ""},
             %{path: "notes/first.md", title: "First note", dir: "notes"}
           ] = Plans.list()
  end

  test "list/1 counts the questions without an answer", %{tmp_dir: tmp} do
    File.write!(Path.join(tmp, "a.md"), """
    # A

    ```question
    Open?
    ```

    ```question
    Done?
    --- answer
    Yes.
    ```

    ````question
    Open, with ```code```?
    --- answer
    ````

    - ```question
      Inside a list: not a block of the plan.
      ```
    """)

    File.write!(Path.join(tmp, "b.md"), "# B\n")

    assert [%{path: "a.md", open: 2}, %{path: "b.md", open: 0}] = Plans.list(tmp)
  end

  test "render/1 renders tables, highlighted code and a table of contents" do
    {:ok, plan} = Plans.render("roadmap.md")
    assert plan.title == "Roadmap"
    assert plan.html =~ ~s(<h2 id="goals">)
    assert plan.html =~ "<table>"
    assert plan.html =~ ~s(<pre class="lumis"><code class="language-elixir")
    assert plan.html =~ ~s(<span class="l-keyword-function">defmodule</span>)

    assert plan.toc == [
             %{level: 2, id: "goals", text: "Goals"},
             %{level: 3, id: "sub-goal", text: "Sub goal"}
           ]
  end

  test "titles keep underscores and drop code and bold markers", %{tmp_dir: tmp} do
    File.write!(Path.join(tmp, "a.md"), "# The `pyro_solid` **port**\n")
    assert [%{title: "The pyro_solid port"}] = Plans.list(tmp)
  end

  test "render/1 escapes raw HTML" do
    {:ok, plan} = Plans.render("roadmap.md")
    refute plan.html =~ "<script>"
  end

  test "links and inline code that name a plan point at the reader" do
    {:ok, plan} = Plans.render("roadmap.md")
    assert plan.html =~ ~s(href="/plans/notes/first.md#details")
    assert plan.html =~ ~s(<a href="/plans/notes/first.md"><code>plans/notes/first.md</code></a>)

    {:ok, note} = Plans.render("notes/first.md")
    assert note.html =~ ~s(href="/plans/roadmap.md")
  end

  test "render/1 refuses missing files, other extensions and paths outside the directory" do
    assert {:error, :enoent} = Plans.render("missing.md")
    assert {:error, :not_markdown} = Plans.render("notes/readme.txt")
    assert {:error, {:outside_library, _}} = Plans.render("../../mix.md")
  end
end

defmodule Pyro.Studio.PlansWriteTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Plans

  @moduletag :tmp_dir

  @plan """
  # Plan

  Intro.

  ```question
  Which one?
  ```
  """

  setup %{tmp_dir: dir} do
    File.write!(Path.join(dir, "p.md"), @plan)
    {:ok, plan} = Plans.load("p.md", dir)
    %{dir: dir, plan: plan, plan_file: Path.join(dir, "p.md")}
  end

  test "load/2 counts the questions", %{plan: plan} do
    assert plan.questions == %{open: 1, answered: 0}
    assert [%{kind: :heading}, %{kind: :block}, %{kind: :question}] = plan.blocks
  end

  test "load/2 lists every question in the contents, under its heading", %{dir: dir} do
    File.write!(Path.join(dir, "q.md"), """
    # Plan

    ```question
    Before any **heading**?
    ```

    ## Section

    ```question
    **Sort rows.** Data, or `sort_rule` children?
    --- answer
    Data.
    ```

    ### Sub

    ```question
    **The `~PYRO` slots.** Which form?
    ```
    """)

    {:ok, plan} = Plans.load("q.md", dir)

    assert [
             %{
               kind: :question,
               level: 2,
               id: "question-1",
               title: "Before any heading?",
               answered?: false
             },
             %{kind: :heading, level: 2, id: "section", text: "Section"},
             %{kind: :question, level: 3, id: "question-3", title: "Sort rows", answered?: true},
             %{kind: :heading, level: 3, id: "sub", text: "Sub"},
             %{
               kind: :question,
               level: 4,
               id: "question-5",
               title: "The ~PYRO slots",
               answered?: false
             }
           ] = plan.toc
  end

  test "update_block/4 replaces a block and gives the text before and after", ctx do
    intro = Enum.at(ctx.plan.blocks, 1)

    assert {:ok, %{before: @plan, after: after_}} =
             Plans.update_block("p.md", intro, "Better intro.", ctx.dir)

    assert File.read!(ctx.plan_file) == after_
    assert after_ =~ "# Plan\n\nBetter intro.\n\n```question"
  end

  test "update_block/4 finds a block that moved, and refuses one that changed", ctx do
    intro = Enum.at(ctx.plan.blocks, 1)
    File.write!(ctx.plan_file, "Added on top.\n\n" <> @plan)
    assert {:ok, _} = Plans.update_block("p.md", intro, "Moved intro.", ctx.dir)
    assert File.read!(ctx.plan_file) =~ "Added on top.\n\n# Plan\n\nMoved intro."

    File.write!(ctx.plan_file, String.replace(@plan, "Intro.", "Someone else's intro."))
    assert {:error, :conflict} = Plans.update_block("p.md", intro, "Mine.", ctx.dir)
    assert File.read!(ctx.plan_file) =~ "Someone else's intro."
  end

  test "answer/4 stores the answer in the question block", ctx do
    question = Enum.at(ctx.plan.blocks, 2)
    assert {:ok, _} = Plans.answer("p.md", question, "The first.", ctx.dir)
    assert File.read!(ctx.plan_file) =~ "```question\nWhich one?\n--- answer\nThe first.\n```\n"

    {:ok, plan} = Plans.load("p.md", ctx.dir)
    assert plan.questions == %{open: 0, answered: 1}
    assert %{answer: "The first."} = Enum.at(plan.blocks, 2)
  end

  test "delete/2 and restore/4 remove a plan and bring it back", ctx do
    assert {:ok, @plan} = Plans.delete("p.md", ctx.dir)
    refute File.exists?(ctx.plan_file)
    assert :ok = Plans.restore("p.md", @plan, nil, ctx.dir)
    assert File.read!(ctx.plan_file) == @plan
  end

  test "restore/4 refuses when the file changed after the change", ctx do
    intro = Enum.at(ctx.plan.blocks, 1)
    {:ok, %{before: before, after: after_}} = Plans.update_block("p.md", intro, "New.", ctx.dir)
    File.write!(ctx.plan_file, after_ <> "\nMore.\n")
    assert {:error, :conflict} = Plans.restore("p.md", before, after_, ctx.dir)
  end
end
