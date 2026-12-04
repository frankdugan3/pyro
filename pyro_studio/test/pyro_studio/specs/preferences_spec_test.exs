defmodule Pyro.Studio.Specs.PreferencesTest do
  # Preferences (plans/dsl.md 8.4.3): the button opens the menu; each design
  # preference is a row of icon radios. A choice, by pointer or by the arrow
  # keys, sets its attribute on `<html>` and saves it; the default removes
  # both; and the row follows a change made elsewhere.
  use Pyro.Studio.Spec, component: "preferences"

  @density ~s|document.documentElement.getAttribute("data-pyro-density")|
  @saved ~s|localStorage.getItem("data-pyro-density")|
  @checked ~s|$spec.host.querySelector('[data-preference="density"] input:checked')?.value|

  spec "a choice applies to the page and stays; the default removes it", %{session: s} do
    page = open!(s, "default")
    js(page, ~s|localStorage.removeItem("data-pyro-density")|)

    Browser.click!(page.frame, ~s|[data-part~="trigger"]|)
    assert js(page, ~s|$spec.part("menu").matches(":popover-open")|) == true

    assert js(
             page,
             ~s|$spec.host.querySelector('[data-preference="density"]').getAttribute("role")|
           ) == "radiogroup"

    Browser.click!(page.frame, ~s|[data-preference="density"] [data-value="compact"]|)
    assert js(page, @density) == "compact"
    assert js(page, @saved) == "compact"
    assert js(page, @checked) == "compact"

    Browser.click!(page.frame, ~s|[data-preference="density"] [data-value="comfortable"]|)
    assert js(page, @density) == nil
    assert js(page, @saved) == nil
  end

  spec "the arrow keys move in a row and choose", %{session: s} do
    page = open!(s, "inline")
    js(page, ~s|localStorage.removeItem("data-pyro-density")|)

    js(page, ~s|$spec.host.querySelector('[data-preference="density"] input:checked').focus()|)
    Browser.press_focused!(page.frame, "ArrowRight")
    assert js(page, @density) == "compact"
    assert js(page, @checked) == "compact"
    assert js(page, ~s|document.activeElement.value|) == "compact"

    Browser.press_focused!(page.frame, "ArrowLeft")
    assert js(page, @density) == nil
    assert js(page, @checked) == "comfortable"
  end

  spec "a choice made elsewhere shows", %{session: s} do
    page = open!(s, "inline")
    js(page, ~s|document.documentElement.setAttribute("data-pyro-density", "compact")|)
    Browser.wait_for!(page.frame, "#{@checked} === 'compact'")
    js(page, ~s|document.documentElement.removeAttribute("data-pyro-density")|)
    Browser.wait_for!(page.frame, "#{@checked} === 'comfortable'")
  end
end
