defmodule Pyro.Studio.Web.PlansConfirmBrowserTest do
  # A button with `data-confirm` asks first, in a real browser: Studio
  # handles the attribute itself (`assets/studio/app.ts`), so a refused
  # "Delete plan" keeps the plan, and an accepted one deletes it.
  use ExUnit.Case, async: false

  alias Pyro.Studio.Browser

  @moduletag :browser
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    previous = Application.fetch_env!(:pyro_studio, :plans_path)
    File.write!(Path.join(tmp, "doomed.md"), "# Doomed\n\nA plan to delete.\n")
    Application.put_env(:pyro_studio, :plans_path, tmp)
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)
      Application.put_env(:pyro_studio, :plans_path, previous)
    end)

    %{browser: browser, plan_file: Path.join(tmp, "doomed.md")}
  end

  test "Delete plan asks first, and a refusal keeps the plan", %{
    browser: browser,
    plan_file: plan_file
  } do
    frame =
      browser
      |> Browser.new_page!()
      |> Browser.goto!("/plans/doomed.md")
      |> Browser.wait_for!(
        "window.liveSocket?.isConnected() && document.querySelector('#plan-delete')"
      )

    # Refuse: the question is asked, and nothing reaches the server.
    Browser.eval!(frame, """
    window.__asked = [];
    window.confirm = (message) => { window.__asked.push(message); return false; };
    """)

    Browser.click!(frame, "#plan-delete")

    assert Browser.eval!(frame, "window.__asked") == [
             "Delete plans/doomed.md? You can undo it from this page."
           ]

    Browser.eval!(frame, "new Promise((resolve) => setTimeout(resolve, 500))")
    assert File.exists?(plan_file)
    assert Browser.eval!(frame, "location.pathname") == "/plans/doomed.md"

    # Accept: the plan is deleted.
    Browser.eval!(frame, "window.confirm = () => true;")
    Browser.click!(frame, "#plan-delete")
    Browser.wait_for!(frame, "location.pathname === '/plans'")
    refute File.exists?(plan_file)
  end
end
