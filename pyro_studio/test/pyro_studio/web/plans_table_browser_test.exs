defmodule Pyro.Studio.Web.PlansTableBrowserTest do
  # The keys of the table editor (the PlanTable hook in `assets/studio/app.ts`),
  # in a real browser: Enter moves down a column, Shift+Enter up, a new row
  # takes the focus, and Ctrl+Enter saves.
  use ExUnit.Case, async: false

  alias Pyro.Studio.Browser

  @moduletag :browser
  @moduletag :tmp_dir

  @plan """
  # Tables

  | Name | Status |
  |------|--------|
  | one  | open   |
  | two  | done   |
  """

  setup %{tmp_dir: tmp} do
    previous = Application.fetch_env!(:pyro_studio, :plans_path)
    File.write!(Path.join(tmp, "tables.md"), @plan)
    Application.put_env(:pyro_studio, :plans_path, tmp)
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)
      Application.put_env(:pyro_studio, :plans_path, previous)
    end)

    %{browser: browser, plan_file: Path.join(tmp, "tables.md")}
  end

  defp focused(frame), do: Browser.eval!(frame, "document.activeElement.id")

  defp wait_focus(frame, id),
    do: Browser.wait_for!(frame, "document.activeElement.id === #{inspect(id)}")

  test "Enter moves down a column, a new row takes the focus, Ctrl+Enter saves",
       %{browser: browser, plan_file: plan_file} do
    {_page, frame} = Browser.new_session!(browser)

    frame
    |> Browser.goto!("/plans/tables.md")
    |> Browser.wait_for!("window.liveSocket?.isConnected() && document.querySelector('#block-1')")
    |> Browser.click!("#block-1 .plan-block-tools button:text('Edit')", force: true)
    |> wait_focus("table-1-cell-0-0")

    Browser.press_focused!(frame, "Enter")
    assert focused(frame) == "table-1-cell-1-0"
    Browser.press_focused!(frame, "Enter")
    Browser.press_focused!(frame, "Enter")
    # The last row: the focus stays, and nothing is submitted.
    assert focused(frame) == "table-1-cell-2-0"
    Browser.press_focused!(frame, "Shift+Enter")
    assert focused(frame) == "table-1-cell-1-0"

    Browser.click!(frame, ~s(button[aria-label="Add row after row 1"]))
    wait_focus(frame, "table-1-cell-2-0")
    assert File.read!(plan_file) == @plan

    for key <- ~w(n e w), do: Browser.press_focused!(frame, key)
    Browser.press_focused!(frame, "Control+Enter")
    Browser.wait_for!(frame, "!document.querySelector('#block-table-1')")

    assert File.read!(plan_file) =~ "| one  | open   |\n| new  |        |\n| two  | done   |\n"
  end
end
