defmodule PyroManiac.Fixtures.Stack do
  @moduledoc false
  # Users as one image: `:pm-presence` fills its collection and its label.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_stack do
    description "Users."
    guide("A component with a collection of users, for the tests of `:pm-presence`.")

    prop(:label, :string, text?: true, required?: true, doc: "The users, named.")

    collection :users do
      doc("The users.")
      key(:id)
      shape(id: :string, name: :string)
      whole(true)
    end

    template(~PYRO"""
    <span role="img" aria-label={label}><span :for={u <- users} :key={u.id}>{u.name}</span></span>
    """)
  end
end

defmodule PyroManiac.Fixtures.Shell do
  @moduledoc false
  # A shell: `:pm-navigation` fills its `nav` slot.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_shell do
    description "A shell."
    guide("A component with a `nav` slot, for the tests of `:pm-navigation`.")

    slot(:nav, doc: "The menu.")
    slot(:inner_block, doc: "The page.")

    template(~PYRO"""
    <div><nav aria-label="Main"><:slot name="nav" /></nav><main><:slot /></main></div>
    """)
  end
end

defmodule PyroManiac.Fixtures.PhoneShell do
  @moduledoc false
  # A shell with a phone menu: `:pm-navigation` keeps `menu_open`.
  use Pyro.Component, design: "test/support/template/design.json"

  component :fixture_phone_shell do
    description "A shell with a phone menu."
    guide("A component with a `nav` slot and `menu_open`, for the tests of `:pm-navigation`.")

    prop(:menu_open, :boolean, default: false, doc: "The menu shows.")
    slot(:nav, doc: "The menu.")
    slot(:inner_block, doc: "The page.")
    event(:open_menu, doc: "Open the menu.")
    event(:close_menu, doc: "Close the menu.")

    template(~PYRO"""
    <div><nav :if={menu_open} aria-label="Main"><:slot name="nav" /></nav><main><:slot /></main></div>
    """)
  end
end
