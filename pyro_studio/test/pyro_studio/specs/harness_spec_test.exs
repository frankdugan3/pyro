defmodule Pyro.Studio.Specs.HarnessTest do
  # The spec harness itself (test/support/spec.ex): `$spec.part` finds the
  # component's own parts. ConfirmDialog names its Button roots `cancel` and
  # `confirm`; the Buttons' own `label` parts are not ConfirmDialog's.
  use Pyro.Studio.Spec, component: "confirm_dialog"

  spec "$spec.part finds the component's own parts, not a nested component's", %{session: s} do
    page = open!(s, "default")

    # A nested component's parts are left out.
    assert js(page, ~s|$spec.host.querySelector('[data-part~="label"]') !== null|) == true
    assert js(page, ~s|$spec.part("label")|) == nil
    assert js(page, ~s|$spec.parts("label").length|) == 0

    # The nested root that the component names is its part.
    assert js(page, ~s|$spec.part("cancel").classList.contains("pyro-button")|) == true

    # The component's own parts are found.
    assert js(page, ~s|$spec.parts("heading").length|) == 1
  end
end

defmodule Pyro.Studio.Specs.HarnessSlotTest do
  # TextInput renders its input in Field's slot: the input is TextInput's
  # part, Field's label is not.
  use Pyro.Studio.Spec, component: "text_input"

  spec "$spec.part finds the component's parts in a nested component's slot", %{session: s} do
    page = open!(s, "default")

    assert js(page, ~s|$spec.part("control").closest(".pyro-field") !== null|) == true
    assert js(page, ~s|$spec.host.querySelector('[data-part~="label"]') !== null|) == true
    assert js(page, ~s|$spec.part("label")|) == nil
  end
end
