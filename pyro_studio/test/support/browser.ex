defmodule Pyro.Studio.Browser do
  @moduledoc """
  Starts headless Chromium for Studio's browser tests, through `playwright_ex`,
  as `Brewery.Browser` does in the Brewery demo: Playwright's own
  `chromium-headless-shell` from the workspace's `.cache/playwright`, a new
  temporary profile for each launch, and the pinned test fonts. This module
  is the only code that launches a browser.
  """

  alias PlaywrightEx.{Browser, BrowserContext, Frame, Page}

  @timeout 30_000

  defp root, do: Path.expand("../../..", __DIR__)

  defp browsers_path,
    do: System.get_env("PLAYWRIGHT_BROWSERS_PATH") || Path.join(root(), ".cache/playwright")

  defp fontconfig_file,
    do: System.get_env("FONTCONFIG_FILE") || Path.join(root(), ".cache/fonts/fonts.conf")

  @doc """
  The base URL of the test endpoint. It listens on a free port that the OS
  picks for each run (config/test.exs), so concurrent runs do not collide.
  """
  def base_url do
    {:ok, {_ip, port}} = Pyro.Studio.Web.Endpoint.server_info(:http)
    "http://127.0.0.1:#{port}"
  end

  @doc "Starts the Playwright driver and launches headless Chromium."
  def launch! do
    executable =
      System.find_executable("playwright") ||
        raise "the `playwright` executable is not on PATH. Run `mise install` and `mise run browsers`."

    File.exists?(fontconfig_file()) ||
      raise "the test fonts are missing. Run `mise run browsers` in the workspace root."

    {:ok, _} =
      PlaywrightEx.Supervisor.start_link(
        executable: executable,
        timeout: @timeout,
        env: %{
          "PLAYWRIGHT_BROWSERS_PATH" => browsers_path(),
          "FONTCONFIG_FILE" => fontconfig_file()
        }
      )

    {:ok, browser} = PlaywrightEx.launch_browser(:chromium, headless: true, timeout: @timeout)
    browser
  end

  @doc "Opens a new page in a new browser context. Returns the main frame id."
  def new_page!(browser) do
    {:ok, context} = Browser.new_context(browser.guid, timeout: @timeout)
    {:ok, page} = BrowserContext.new_page(context.guid, timeout: @timeout)
    page.main_frame.guid
  end

  @doc """
  Opens a new page in a new browser context, with a 1280 by 720 viewport
  unless `viewport` (`%{width:, height:}`) gives another, such as a phone's.
  Returns `{page_id, frame_id}`: the page drives the mouse, the frame the rest.
  """
  def new_session!(browser, viewport \\ nil) do
    {:ok, context} =
      Browser.new_context(browser.guid,
        viewport: viewport || %{width: 1280, height: 720},
        timeout: @timeout
      )

    {:ok, page} = BrowserContext.new_page(context.guid, timeout: @timeout)
    {page.guid, page.main_frame.guid}
  end

  @doc """
  Closes a page of `new_session!/1`, so a test that opens many pages does
  not keep their renderers. (PlaywrightEx cannot close the context; an
  empty one costs little.)
  """
  def close_page(page) do
    {:ok, _} = Page.close(page, timeout: @timeout)
    :ok
  end

  @doc "Loads `path` of the test endpoint."
  def goto!(frame, path) do
    {:ok, _} = Frame.goto(frame, url: base_url() <> path, timeout: @timeout)
    frame
  end

  @doc "Waits until the JavaScript expression is truthy."
  def wait_for!(frame, expression) do
    {:ok, _} = Frame.wait_for_function(frame, expression: expression, timeout: @timeout)
    frame
  end

  @doc "Evaluates a JavaScript expression and returns its value."
  def eval!(frame, expression) do
    {:ok, value} = Frame.evaluate(frame, expression: expression, timeout: @timeout)
    value
  end

  @doc "A PNG of the rectangle `%{\"x\", \"y\", \"width\", \"height\"}` of the page."
  def screenshot!(page, rect) do
    {:ok, png} =
      Page.screenshot(page,
        clip: Map.new(rect, fn {k, v} -> {String.to_atom(k), v} end),
        timeout: @timeout
      )

    png
  end

  @doc "Moves the real mouse over the element; Playwright selectors pierce shadow roots."
  def hover!(frame, selector) do
    {:ok, _} = Frame.hover(frame, selector: selector, timeout: @timeout)
    frame
  end

  @doc "Focuses the element and presses a key, such as `Escape` or `Shift+Tab`."
  def press!(frame, selector, key) do
    {:ok, _} = Frame.press(frame, selector: selector, key: key, timeout: @timeout)
    frame
  end

  @doc """
  Presses a key on the element that has the focus, through shadow roots.
  `Frame.press` needs a selector, so the focused element gets a marker
  attribute first.
  """
  def press_focused!(frame, key) do
    eval!(frame, """
    (() => {
      window.__specFocused?.removeAttribute("data-spec-focused");
      let el = document.activeElement;
      while (el && el.shadowRoot && el.shadowRoot.activeElement) el = el.shadowRoot.activeElement;
      el.setAttribute("data-spec-focused", "");
      window.__specFocused = el;
    })()
    """)

    press!(frame, "[data-spec-focused]", key)
  end

  @doc "Chooses the option with this value in a `<select>`, as the user does."
  def select!(frame, selector, value) do
    {:ok, _} = Frame.select_option(frame, selector: selector, options: [value], timeout: @timeout)
    frame
  end

  @doc """
  Chooses files in the file input at `selector`, as the file dialog does:
  `files` are `{name, mime_type, contents}`.
  """
  def set_input_files!(frame, selector, files) do
    payloads =
      for {name, mime_type, contents} <- files,
          do: %PlaywrightEx.FilePayload{name: name, mime_type: mime_type, buffer: contents}

    {:ok, _} =
      Frame.set_input_files(frame, selector: selector, payloads: payloads, timeout: @timeout)

    frame
  end

  @doc """
  Clicks the element with the real mouse. `force: true` clicks an element
  that Playwright counts as not enabled, such as one with `aria-disabled`,
  as a user can.
  """
  def click!(frame, selector, opts \\ []) do
    {:ok, _} =
      Frame.click(
        frame,
        [selector: selector, timeout: @timeout] ++ Keyword.take(opts, [:force, :position])
      )

    frame
  end

  @doc "Clicks with the real mouse at `{x, y}`, in viewport pixels."
  def click_at!(page, {x, y}) do
    {:ok, _} = Page.mouse_move(page, x: x, y: y, timeout: @timeout)
    {:ok, _} = Page.mouse_down(page, timeout: @timeout)
    {:ok, _} = Page.mouse_up(page, timeout: @timeout)
    page
  end

  @doc """
  Drags with the real mouse from `{x, y}` to `{x, y}`, in viewport pixels,
  through `steps` moves, so pointer drags pass their start threshold.
  """
  def drag!(page, from, to, steps \\ 12) do
    page
    |> hold!(from, to, steps)
    |> release!(to)
  end

  @doc """
  Presses the real mouse at `{x, y}` and moves it to `{x, y}`, in viewport
  pixels, through `steps` moves, and keeps the button down: `release!/2`
  ends the drag.
  """
  def hold!(page, {x1, y1}, {x2, y2}, steps \\ 12) do
    {:ok, _} = Page.mouse_move(page, x: x1, y: y1, timeout: @timeout)
    {:ok, _} = Page.mouse_down(page, timeout: @timeout)

    for i <- 1..steps do
      x = x1 + (x2 - x1) * i / steps
      y = y1 + (y2 - y1) * i / steps
      {:ok, _} = Page.mouse_move(page, x: x, y: y, timeout: @timeout)
    end

    page
  end

  @doc "Moves the held mouse to `{x, y}`, in viewport pixels, and releases it."
  def release!(page, {x, y}) do
    {:ok, _} = Page.mouse_move(page, x: x, y: y, timeout: @timeout)
    {:ok, _} = Page.mouse_up(page, timeout: @timeout)
    page
  end

  @doc "Closes the browser."
  def close(browser), do: Browser.close(browser.guid, timeout: @timeout)
end
