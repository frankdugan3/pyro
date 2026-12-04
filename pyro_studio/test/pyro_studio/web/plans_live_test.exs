defmodule Pyro.Studio.Web.PlansLiveTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Fixtures
  alias Pyro.Studio.Plans

  @moduletag :tmp_dir

  @plan """
  # Editable

  Intro paragraph.

  Second paragraph.

  ```question
  Which **one**?
  ```
  """

  # The reader works on a copy of the fixture plans, plus an editable plan.
  setup %{tmp_dir: tmp} do
    previous = Application.fetch_env!(:pyro_studio, :plans_path)
    File.cp_r!(Path.join(Fixtures.fixtures_path(), "plans"), tmp)
    File.write!(Path.join(tmp, "editable.md"), @plan)
    Application.put_env(:pyro_studio, :plans_path, tmp)
    on_exit(fn -> Application.put_env(:pyro_studio, :plans_path, previous) end)
    %{plan_file: Path.join(tmp, "editable.md")}
  end

  test "/plans opens the first plan, with the list and the contents", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/plans")

    assert has_element?(view, "#plan-editable.selected", "Editable")
    assert has_element?(view, "#plan-roadmap", "Roadmap")
    assert has_element?(view, "#plan-notes-first", "First note")
  end

  test "a plan renders block by block, with highlighting and contents", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/plans/roadmap.md")

    assert has_element?(view, "#plan .plan-block h2#goals", "Goals")
    assert has_element?(view, "#plan-toc a[href='#sub-goal']", "Sub goal")
    assert has_element?(view, "#plan pre.lumis .l-keyword-function", "defmodule")
    refute render(view) =~ "<script>alert"
  end

  test "a plan link patches to that plan", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/plans/roadmap.md")
    view |> element("#plan-notes-first") |> render_click()

    assert_patch(view, "/plans/notes/first.md")
    assert has_element?(view, "#plan h1", "First note")
    # The PlanBlocks hook scrolls to the top when this changes.
    assert has_element?(view, "#plan[data-path='notes/first.md']")
  end

  test "an unknown plan shows an error", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/plans/nope.md")
    assert has_element?(view, "#plan-error", "There is no such plan.")
  end

  describe "block editing" do
    test "Edit opens the block's Markdown; Save writes it", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, "/plans/editable.md")

      view |> element("#block-1 button", "Edit") |> render_click()
      assert has_element?(view, "#block-source-1", "Intro paragraph.")
      assert has_element?(view, "#block-form-1 button[type=submit]", "Save")
      assert has_element?(view, "#block-form-1 button", "Cancel")

      view |> form("#block-form-1", source: "Better *intro*.") |> render_submit()

      assert File.read!(ctx.plan_file) =~ "# Editable\n\nBetter *intro*.\n\nSecond paragraph."
      assert has_element?(view, "#block-1 em", "intro")
      assert has_element?(view, "#plan-undo-label", "Saved the block.")
      refute has_element?(view, "#block-form-1")
    end

    test "a click on a block opens its editor, and Cancel drops the change",
         %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, "/plans/editable.md")

      render_hook(view, "edit_block", %{"index" => "2"})
      assert has_element?(view, "#block-source-2", "Second paragraph.")

      # Another block does not open while one is being edited.
      render_hook(view, "edit_block", %{"index" => "1"})
      refute has_element?(view, "#block-form-1")

      view |> element("#block-form-2 button", "Cancel") |> render_click()
      refute has_element?(view, "#block-form-2")
      assert File.read!(ctx.plan_file) == @plan
    end

    test "Delete removes a block, and Undo brings it back", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, "/plans/editable.md")

      view |> element("#block-2 button", "Delete") |> render_click()
      assert File.read!(ctx.plan_file) == String.replace(@plan, "Second paragraph.\n\n", "")
      assert has_element?(view, "#plan-undo-label", "Deleted a block.")

      view |> element("#plan-undo") |> render_click()
      assert File.read!(ctx.plan_file) == @plan
      assert has_element?(view, "#block-2", "Second paragraph.")
    end

    test "a save does not overwrite a block that changed on disk", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, "/plans/editable.md")
      view |> element("#block-1 button", "Edit") |> render_click()

      File.write!(ctx.plan_file, String.replace(@plan, "Intro paragraph.", "Agent's intro."))
      Plans.broadcast()
      assert has_element?(view, "#plan-stale")

      view |> form("#block-form-1", source: "Mine.") |> render_submit()
      assert File.read!(ctx.plan_file) =~ "Agent's intro."
      assert has_element?(view, "#plan-notice", "changed on disk")
      assert has_element?(view, "#block-1", "Agent's intro.")
    end
  end

  test "the contents link every question, with its state", %{conn: conn} = ctx do
    {:ok, view, _html} = live(conn, "/plans/editable.md")

    assert has_element?(
             view,
             "#toc-question-3[href='#question-3'][data-state=open]",
             "Which one?"
           )

    assert has_element?(view, "#question-3")

    view |> form("#answer-3-0", answer: "The second.") |> render_submit()
    assert File.read!(ctx.plan_file) =~ "--- answer\nThe second."
    assert has_element?(view, "#toc-question-3[data-state=answered]", "(answered)")
  end

  describe "questions" do
    test "an answer is saved into the question block", %{conn: conn} = ctx do
      {:ok, view, _html} = live(conn, "/plans/editable.md")

      assert has_element?(view, "#question-3[data-state=open] strong", "one")
      assert has_element?(view, "#plan-question-count", "0 of 1 questions answered")
      assert has_element?(view, "#plan-open-editable[title='1 unanswered question']", "1")
      refute has_element?(view, "#plan-open-roadmap")
      assert has_element?(view, "#answer-3-0 button[type=submit]", "Save answer")
      # Alt+Enter saves, the chord of Alt+N and Alt+P.
      assert has_element?(view, "#answer-text-3-0[data-submit-chord=alt]")

      view |> form("#answer-3-0", answer: "The second.") |> render_submit()

      assert File.read!(ctx.plan_file) =~
               "```question\nWhich **one**?\n--- answer\nThe second.\n```\n"

      assert has_element?(view, "#question-3[data-state=answered]")
      assert has_element?(view, "#answer-text-3-1", "The second.")
      assert has_element?(view, "#plan-question-count", "1 of 1 questions answered")
      refute has_element?(view, "#plan-open-editable")
    end

    test "Cancel puts the stored answer back", %{conn: conn} = ctx do
      File.write!(
        ctx.plan_file,
        String.replace(@plan, "Which **one**?\n", "Which **one**?\n--- answer\nStored.\n")
      )

      {:ok, view, _html} = live(conn, "/plans/editable.md")
      assert has_element?(view, "#answer-text-3-0", "Stored.")

      view |> element("#answer-3-0 button", "Cancel") |> render_click()
      assert has_element?(view, "#answer-text-3-1", "Stored.")
      refute has_element?(view, "#answer-3-0")
    end
  end

  test "Delete plan removes the file after a confirmation, and Undo restores it",
       %{conn: conn} = ctx do
    {:ok, view, _html} = live(conn, "/plans/editable.md")
    assert has_element?(view, "#plan-delete[data-confirm]")

    view |> element("#plan-delete") |> render_click()
    refute File.exists?(ctx.plan_file)
    assert_patch(view, "/plans")
    refute has_element?(view, "#plan-editable")

    view |> element("#plan-undo") |> render_click()
    assert File.read!(ctx.plan_file) == @plan
    assert_patch(view, "/plans/editable.md")
  end

  test "the plans reader has the color mode", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/plans")
    assert has_element?(view, ".plan-toolbar #ui-theme #ui-theme-system[aria-pressed=true]")
    view |> element("#ui-theme-light") |> render_click()
    assert has_element?(view, "#ui-theme-light[aria-pressed=true]")
  end

  test "the Studio sidebar links to the plans", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")
    assert has_element?(view, "#plans-open[href='/plans']")
  end
end
