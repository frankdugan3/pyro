defmodule PyroManiac.Template.CommandsTest do
  # An app `:shortcut` against the built-in commands of PyroManiac on its
  # page (`PyroManiac.Template.Ash.Commands`): record Previous and Next of
  # a layer, a form's Save, and the views of a `:pm-bind` switcher.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Parser, Types}
  alias PyroManiac.Fixtures.Brew, warn: false
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.Commands

  doctest Commands

  @ext [Ash]
  @button "PyroManiac.Fixtures.Button"
  @table "PyroManiac.Fixtures.Table"

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  defp messages(source, props \\ []) do
    {:ok, nodes} = Parser.parse(source, extensions: @ext, env: __ENV__)

    {_nodes, errors} =
      Types.check(
        nodes,
        Types.standalone_env(props: props, extensions: @ext, component: &component/1)
      )

    Enum.map(errors, & &1.message)
  end

  defp shortcut(keys), do: ~s|<#{@button} :shortcut="mine: #{keys}">Mine</#{@button}>|

  @switch ~S"""
  <PyroManiac.Fixtures.Switch label="Views" :pm-bind="tab">
    <PyroManiac.Fixtures.Tab value="one">One</PyroManiac.Fixtures.Tab>
    <PyroManiac.Fixtures.Tab value="two">Two</PyroManiac.Fixtures.Tab>
  </PyroManiac.Fixtures.Switch>
  """

  @rows ~s|<#{@table} :pm-read="bs <- Brew.Batch.read limit 5"><:row :let={b}><PyroManiac.Fixtures.Link :pm-to="PyroManiac.Fixtures.BatchPage(id: {b.id})" :pm-open-in="drawer">{b.batch_number}</PyroManiac.Fixtures.Link></:row></#{@table}>|

  @get ~S|<div :pm-get="batch <- Brew.Batch.read where id == {id}">{batch.batch_number}</div>|

  @form ~s|<#{@button} :pm-run={create(Brew.Batch)}>New</#{@button}>|

  test "the commands have the ids and keys of the runtime" do
    assert Enum.map(Commands.names(), &{Commands.command(&1).id, Commands.command(&1).keys}) ==
             [
               {"PyroManiac:record_previous", "K"},
               {"PyroManiac:record_next", "J"},
               {"PyroManiac:save", "Mod+S"},
               {"PyroManiac:view_next", "V"},
               {"PyroManiac:view_previous", "Shift+V"}
             ]
  end

  describe "a shortcut with the keys of a built-in command on the page" do
    test "the views of a `:pm-bind` switcher" do
      assert messages(@switch <> shortcut("V")) == [
               "`:shortcut=\"mine: V\"` takes V, which the built-in command `PyroManiac:view_next` (Next view, V) has on this page: the `:pm-bind` view switcher. Give the shortcut other keys."
             ]

      assert [message] = messages(@switch <> shortcut("Shift+V"))
      assert message =~ "`PyroManiac:view_previous` (Previous view, Shift+V)"
    end

    test "record Previous and Next of a layer opened from a read's rows" do
      assert messages(@rows <> shortcut("J")) == [
               "`:shortcut=\"mine: J\"` takes J, which the built-in command `PyroManiac:record_next` (Next record, J) has on this page: the record navigation of the layer that this `:pm-to` opens. Give the shortcut other keys."
             ]
    end

    test "record Previous and Next of a record page that a list opens as a layer" do
      assert [message] = messages(@get <> shortcut("G | K"), id: :id)
      assert message =~ "takes K, which the built-in command `PyroManiac:record_previous`"
    end

    test "the Save of a form, Mod+S against Ctrl+S" do
      assert messages(@form <> shortcut("Ctrl+S")) == [
               "`:shortcut=\"mine: Ctrl+S\"` takes Ctrl+S, which the built-in command `PyroManiac:save` (Save, Mod+S) has on this page: the Save of the form that `:pm-run` opens. Give the shortcut other keys."
             ]

      assert [_] = messages(@form <> shortcut("Mod+S"))
      assert [_] = messages(@form <> @form <> shortcut("Meta+S"))
    end
  end

  describe "accepted" do
    test "a shortcut with other keys" do
      assert messages(@switch <> shortcut("Alt+V")) == []
      assert messages(@rows <> shortcut("N")) == []
      assert messages(@get <> shortcut("G J"), id: :id) == []
      assert messages(@form <> shortcut("Mod+Shift+S")) == []
    end

    test "the keys of a command that the page does not have" do
      assert messages(shortcut("J") <> shortcut_two("V")) == []

      # A link to a page, not a layer, has no record navigation.
      link =
        ~s|<#{@table} :pm-read="bs <- Brew.Batch.read limit 5"><:row :let={b}><PyroManiac.Fixtures.Link :pm-to="PyroManiac.Fixtures.BatchPage(id: {b.id})">{b.batch_number}</PyroManiac.Fixtures.Link></:row></#{@table}>|

      assert messages(link <> shortcut("J")) == []
    end
  end

  defp shortcut_two(keys), do: ~s|<#{@button} :shortcut="other: #{keys}">Other</#{@button}>|
end
