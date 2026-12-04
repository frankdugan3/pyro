defmodule Pyro.Studio.Browser.ForceStatesTest do
  # Studio forces `:hover` with a style transform
  # (`force-states.js`), because a page cannot force a pseudo-class. This
  # test loads a real preview page in headless Chromium and checks that the
  # forced hover gives the same computed styles as a real mouse hover.
  use ExUnit.Case, async: false

  alias Pyro.Studio.Browser

  @moduletag :browser
  @moduletag timeout: 120_000

  @dist Path.expand("../../../../dist", __DIR__)
  @cell "/preview/button/default/default--variant-solid--intent-neutral--light?target=live_view"
  @root ~s|document.querySelector(".pyro-button")|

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

  test "a forced :hover gives the computed styles of a real hover", %{chromium: browser} do
    frame =
      browser
      |> Browser.new_page!()
      |> Browser.goto!(@cell)
      # The preview client adds the stylesheets after the page loads.
      |> Browser.wait_for!("#{@root} && getComputedStyle(#{@root}).display === 'inline-flex'")

    # The control's background has a transition; read the end state.
    style =
      "(() => { const el = #{@root}; el.style.transition = 'none'; const s = getComputedStyle(el); return {bg: s.backgroundColor, color: s.color}; })()"

    rest = Browser.eval!(frame, style)
    Browser.eval!(frame, "#{@root}.setAttribute('data-pyro-force', 'hover')")
    forced = Browser.eval!(frame, style)
    Browser.eval!(frame, "#{@root}.removeAttribute('data-pyro-force')")

    hovered = frame |> Browser.hover!(".pyro-button") |> Browser.eval!(style)

    assert forced != rest, "the forced hover changed nothing: #{inspect(rest)}"
    assert forced == hovered, "forced #{inspect(forced)}, real hover #{inspect(hovered)}"
  end
end
