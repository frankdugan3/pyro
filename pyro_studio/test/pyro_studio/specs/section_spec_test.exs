defmodule Pyro.Studio.Specs.SectionTest do
  # Section's toggle (plans/dsl.md 8.4.4), until the behavior specs of 5.3.
  use Pyro.Studio.Spec, component: "section"

  spec "the toggle hides and shows the content, and sends toggle", %{session: s} do
    page = open!(s, "collapsible")
    record!(page, ["toggle"])

    expanded = ~s|$spec.part("toggle").getAttribute("aria-expanded")|
    hidden = ~s|$spec.part("content").hidden|
    assert js(page, expanded) == "true"
    assert js(page, hidden) == false

    Browser.click!(page.frame, ~s|[data-part~="toggle"]|)
    assert js(page, expanded) == "false"
    assert js(page, hidden) == true

    Browser.click!(page.frame, ~s|[data-part~="toggle"]|)
    assert js(page, expanded) == "true"
    assert js(page, hidden) == false
  end

  spec "with open, the caller owns the state", %{session: s} do
    page = open!(s, "closed")
    Browser.click!(page.frame, ~s|[data-part~="toggle"]|)
    assert js(page, ~s|$spec.part("toggle").getAttribute("aria-expanded")|) == "false"
    assert js(page, ~s|$spec.part("content").hidden|) == true
  end
end
