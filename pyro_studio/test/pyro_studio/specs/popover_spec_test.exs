defmodule Pyro.Studio.Specs.PopoverTest do
  # Popover's native opening (plans/dsl.md 8.4.4), until the behavior specs
  # of 5.3: it shows in the top layer next to its anchor, and Escape closes
  # it. No hook runs, so both targets take part.
  use Pyro.Studio.Spec, component: "popover"

  @open ~s|$spec.host.matches(":popover-open")|

  spec "it opens in the top layer, and Escape closes it", %{session: s} do
    page = open!(s, "default")
    assert js(page, @open) == false

    js(page, ~s|$spec.host.showPopover()|)
    assert js(page, @open) == true
    assert js(page, ~s|$spec.rect($spec.host).width > 0|) == true

    js(page, ~s|$spec.host.focus()|)
    Browser.press_focused!(page.frame, "Escape")
    assert js(page, @open) == false
  end
end
