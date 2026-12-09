defmodule Pyro.Studio.Web.PlansTableLiveTest do
  use Pyro.Studio.ConnCase, async: false

  @moduletag :tmp_dir

  @table """
  | Name | Status   |
  |------|:--------:|
  | one  | `a \\| b` |
  | two |\
  """

  @plan """
  # Tables

  Intro.

  #{@table}

  After.
  """

  setup %{tmp_dir: tmp} do
    previous = Application.fetch_env!(:pyro_studio, :plans_path)
    File.write!(Path.join(tmp, "tables.md"), @plan)
    Application.put_env(:pyro_studio, :plans_path, tmp)
    on_exit(fn -> Application.put_env(:pyro_studio, :plans_path, previous) end)
    %{plan_file: Path.join(tmp, "tables.md")}
  end

  defp open_table(conn) do
    {:ok, view, _html} = live(conn, "/plans/tables.md")
    view |> element("#block-2 button", "Edit") |> render_click()
    view
  end

  defp click(view, label),
    do: view |> element(~s(#block-table-2 button[aria-label="#{label}"])) |> render_click()

  defp value(view, id) do
    view
    |> element("#" <> id)
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.attribute("value")
    |> List.first()
  end

  test "a table opens in the grid editor, with a cell per input and the alignments",
       %{conn: conn} do
    view = open_table(conn)

    refute has_element?(view, "#block-form-2")
    assert value(view, "table-2-cell-0-0") == "Name"
    assert value(view, "table-2-cell-0-1") == "Status"
    # The pipe is unescaped for editing, and the short row is padded.
    assert value(view, "table-2-cell-1-1") == "`a | b`"
    assert value(view, "table-2-cell-2-0") == "two"
    assert value(view, "table-2-cell-2-1") == ""

    assert has_element?(view, "#table-2-align-1 legend", "Alignment of column Status")
    assert has_element?(view, "#table-2-align-1 input[value=center][checked]")
    assert has_element?(view, "#table-2-align-0 input[value=none][checked]")
    assert has_element?(view, "#table-2-align-0 label", "Right")
    assert has_element?(view, ~s(#table-2-cell-1-1[aria-label="Row 1, Status"]))
    assert has_element?(view, ~s(#block-table-2 button[aria-label="Remove row 2"]))
    assert has_element?(view, "#block-table-2 button", "Edit as text")
  end

  test "rows, columns, cells and alignments are edited, and Save writes GFM",
       %{conn: conn} = ctx do
    view = open_table(conn)
    form = form(view, "#block-table-2")

    render_change(form, %{
      "head" => %{"0" => "Item"},
      "cell" => %{"0" => %{"0" => "uno"}},
      "align" => %{"0" => "right"}
    })

    click(view, "Add column after Status")
    assert_push_event(view, "plan-table-focus", %{id: "table-2-cell-0-2"})
    assert value(view, "table-2-cell-0-0") == "Item"
    assert has_element?(view, "#table-2-align-2 input[value=none][checked]")

    render_change(form(view, "#block-table-2"), %{
      "head" => %{"2" => "Note"},
      "cell" => %{"0" => %{"2" => "x | y"}},
      "align" => %{"2" => "left"}
    })

    click(view, "Add row after row 2")
    assert_push_event(view, "plan-table-focus", %{id: "table-2-cell-3-0"})
    render_change(form(view, "#block-table-2"), %{"cell" => %{"2" => %{"0" => "three"}}})

    click(view, "Remove row 2")
    assert_push_event(view, "plan-table-focus", %{id: "table-2-cell-2-0"})
    click(view, "Remove column Status")
    assert_push_event(view, "plan-table-focus", %{id: "table-2-cell-0-1"})

    view |> form("#block-table-2") |> render_submit()

    assert File.read!(ctx.plan_file) ==
             String.replace(@plan, @table, """
             |  Item | Note   |
             | ----: | :----- |
             |   uno | x \\| y |
             | three |        |\
             """)

    refute has_element?(view, "#block-table-2")
    assert has_element?(view, "#plan-undo-label", "Saved the table.")
    assert has_element?(view, "#block-2 td", "x | y")
  end

  test "Add row and Add column append; the last column cannot be removed", %{conn: conn} do
    view = open_table(conn)

    view |> element("#block-table-2 button", "Add row") |> render_click()
    assert has_element?(view, "#table-2-cell-3-1")

    view |> element("#block-table-2 button", "Add column") |> render_click()
    assert has_element?(view, "#table-2-cell-3-2")
    assert has_element?(view, ~s(#block-table-2 button[aria-label="Add row after the header"]))

    click(view, "Remove column 3")
    click(view, "Remove column Status")

    assert has_element?(
             view,
             ~s(#block-table-2 button[aria-label="Remove column Name"][disabled])
           )
  end

  test "a table saved unchanged keeps its text, and Cancel drops the changes",
       %{conn: conn} = ctx do
    view = open_table(conn)
    view |> form("#block-table-2") |> render_submit()
    assert File.read!(ctx.plan_file) == @plan

    view = open_table(conn)
    render_change(form(view, "#block-table-2"), %{"head" => %{"0" => "Changed"}})
    click(view, "Add row after row 1")
    view |> element("#block-table-2 button", "Cancel") |> render_click()

    refute has_element?(view, "#block-table-2")
    assert File.read!(ctx.plan_file) == @plan
  end

  test "Edit as text opens the Markdown with the grid's changes", %{conn: conn} = ctx do
    view = open_table(conn)
    render_change(form(view, "#block-table-2"), %{"cell" => %{"1" => %{"1" => "2"}}})
    view |> element("#block-table-2 button", "Edit as text") |> render_click()

    refute has_element?(view, "#block-table-2")

    assert view |> element("#block-source-2") |> render() =~
             "| Name |  Status  |\n| ---- | :------: |\n| one  | `a \\| b` |\n| two  |    2     |"

    view |> form("#block-form-2", source: "| a |\n|---|\n| b |") |> render_submit()
    assert File.read!(ctx.plan_file) == String.replace(@plan, @table, "| a |\n|---|\n| b |")
  end

  test "Edit as text on an unchanged table opens its source as it is", %{conn: conn} do
    view = open_table(conn)
    view |> element("#block-table-2 button", "Edit as text") |> render_click()
    assert has_element?(view, "#block-source-2", "| two |")
  end
end
