defmodule Pyro.Studio.Browser.FileInputUploadTest do
  # FileInput with a LiveView upload (`live_view: :upload`), in headless
  # Chromium: with `?upload=1`, Studio's LiveView preview allows an upload
  # for the component's `upload` prop and passes `@uploads.upload`, so the
  # zone is a live file input and a chosen file goes up to the LiveView.
  use ExUnit.Case, async: false

  alias Pyro.Studio.{Browser, Library}

  @moduletag :browser
  @moduletag timeout: 120_000

  @dist Path.expand("../../../../dist", __DIR__)
  @input ".pyro-file-input input[type=file]"

  setup_all do
    previous = Application.get_env(:pyro_studio, :dist_path)
    Application.put_env(:pyro_studio, :dist_path, @dist)
    browser = Browser.launch!()

    on_exit(fn ->
      Browser.close(browser)
      Application.put_env(:pyro_studio, :dist_path, previous)
    end)

    %{chromium: browser}
  end

  defp open!(browser, query) do
    {:ok, _c, _s, cell} = Library.lookup(Library.stories(@dist), "file_input", "default")

    browser
    |> Browser.new_page!()
    |> Browser.goto!("/preview/file_input/default/#{cell["id"]}?target=live_view#{query}")
    |> Browser.wait_for!(~s|document.documentElement.hasAttribute("data-pyro-ready")|)
  end

  test "a chosen file uploads through FileInput's LiveView rendering", %{chromium: browser} do
    frame = open!(browser, "&upload=1")

    assert Browser.eval!(frame, ~s|document.documentElement.getAttribute("data-pyro-ready")|) ==
             ""

    # The input is LiveView's live file input, and the zone its drop target.
    ref = Browser.eval!(frame, ~s|document.querySelector("#{@input}").dataset.phxUploadRef|)
    assert is_binary(ref) and ref != ""

    assert Browser.eval!(
             frame,
             ~s|document.querySelector('.pyro-file-input [data-part~="zone"]').getAttribute("phx-drop-target")|
           ) == ref

    # From the cell's `accept` and `multiple`.
    assert Browser.eval!(frame, ~s|document.querySelector("#{@input}").accept|) == "image/*"
    assert Browser.eval!(frame, ~s|document.querySelector("#{@input}").multiple|) == true

    frame
    |> Browser.set_input_files!(@input, [{"photo.png", "image/png", "not really a png"}])
    |> Browser.wait_for!(~s|window.__pyroEvents.some((e) => e.type === "upload")|)

    assert [%{"detail" => %{"upload" => "upload", "name" => "photo.png", "size" => 16}}] =
             Browser.eval!(frame, ~s|window.__pyroEvents.filter((e) => e.type === "upload")|)
  end

  test "without ?upload the cell renders a plain file input, as in Solid", %{chromium: browser} do
    frame = open!(browser, "")

    assert Browser.eval!(frame, ~s|document.querySelector("#{@input}").dataset.phxUploadRef|) ==
             nil

    assert Browser.eval!(frame, ~s|document.getElementById("pyro-upload-form")|) == nil
  end
end
