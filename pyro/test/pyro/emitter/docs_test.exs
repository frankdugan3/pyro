defmodule Pyro.Emitter.DocsTest do
  use ExUnit.Case, async: true

  alias Pyro.Emitter.Docs
  alias Pyro.IR

  @lib %IR.Library{module: Acme, prefix: "acme", design: nil, components: []}

  test "a page lists the keys of the component and of its components" do
    c = %IR.Component{
      module: Acme.Listbox,
      name: :listbox,
      description: "A list of options.",
      keys: [
        %{keys: "ArrowUp | ArrowDown", help: "Previous or next option", component: Acme.Listbox},
        %{keys: "InlineStart | InlineEnd", help: "Previous or next tab", component: Acme.Tabs},
        %{keys: "ArrowUp | ArrowDown", help: "Previous or next option", component: Acme.Listbox}
      ]
    }

    page = Docs.page(@lib, c)

    assert page =~ "## Keys"
    assert page =~ "| `ArrowUp` or `ArrowDown` | Previous or next option |"
    assert page =~ "| `InlineStart` or `InlineEnd` | Previous or next tab (Tabs) |"
    assert page =~ "follow the writing direction"
    assert length(String.split(page, "Previous or next option")) == 2
  end

  test "a page without keys has no keys section" do
    page = Docs.page(@lib, %IR.Component{module: Acme.Badge, name: :badge})
    refute page =~ "## Keys"
  end
end
