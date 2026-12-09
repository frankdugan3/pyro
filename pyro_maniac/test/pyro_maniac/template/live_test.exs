defmodule PyroManiac.Template.LiveTest do
  # `:pm-realtime`, `:pm-presence` and `:pm-navigation` (`PyroManiac.Template.Ash.Live`):
  # their syntax, their checks, and their Solid lowering.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Component, Parser, Types}
  alias PyroManiac.Fixtures.Brew
  alias PyroManiac.Template.Ash
  alias PyroManiac.Template.Ash.{Realtime, RealtimeSyntax}

  @ext [Ash]

  defp parse(source), do: Parser.parse(source, extensions: @ext, env: __ENV__)

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  defp check(source, props) do
    {:ok, nodes} = parse(source)

    Types.check(
      nodes,
      Types.standalone_env(props: props, extensions: @ext, component: &component/1)
    )
  end

  defp messages(source, props \\ []) do
    {_nodes, errors} = check(source, props)
    Enum.map(errors, & &1.message)
  end

  defp tsx(source, props \\ []) do
    {nodes, []} = check(source, props)
    Pyro.Emitter.Solid.template_tsx(nodes, props: props, extensions: @ext)
  end

  describe "the syntax of `:pm-realtime`" do
    test "`reload`, or kinds of change with what each does" do
      {:ok, [%Component{ext: [_read, d]}]} =
        parse(
          ~S|<PyroManiac.Fixtures.Table :pm-read="b <- Brew.Batch.read" :pm-realtime="create prepend, update replace, destroy remove" />|
        )

      assert d.value == %Realtime{on: [create: :prepend, update: :replace, destroy: :remove]}

      {:ok, [%Component{ext: [_read, d]}]} =
        parse(
          ~S|<PyroManiac.Fixtures.Table :pm-read="b <- Brew.Batch.read" :pm-realtime=" reload " />|
        )

      assert d.value == %Realtime{reload: true}
      assert RealtimeSyntax.format(%Realtime{on: [create: :append]}, []) == ["create append"]
      assert RealtimeSyntax.format(%Realtime{reload: true}, []) == ["reload"]

      {:ok, [%Component{ext: [_read, d]}]} =
        parse(
          ~S|<PyroManiac.Fixtures.Table :pm-read="b <- Brew.Batch.read" :pm-realtime="notify" />|
        )

      assert d.value == %Realtime{notify: true}
      assert RealtimeSyntax.format(%Realtime{notify: true}, []) == ["notify"]

      {:ok, [%Component{ext: [_read, d]}]} =
        parse(
          ~S|<PyroManiac.Fixtures.Table :pm-read="b <- Brew.Batch.read" :pm-realtime="create notify, update replace" />|
        )

      assert d.value == %Realtime{on: [create: :notify, update: :replace]}

      assert RealtimeSyntax.highlight("update replace") == [
               {0, 6, "keyword"},
               {7, 14, "constant"}
             ]
    end

    test "errors" do
      for {value, message} <- [
            {"update remove",
             "`update` is `update replace`, `update reload` or `update notify`, not `update remove`."},
            {"update replace, update reload", "`update` is given twice."},
            {"later", "`:pm-realtime` is `reload`, `notify`, or kinds of change"},
            {"", "`:pm-realtime` is `reload`, `notify`, or kinds of change"}
          ] do
        assert {:error, [error | _]} =
                 parse(
                   ~s|<PyroManiac.Fixtures.Table :pm-read="b <- Brew.Batch.read" :pm-realtime="#{value}" />|
                 )

        assert error.message =~ message, value
      end
    end

    test "it belongs beside a read" do
      assert [message] =
               messages(~S|<PyroManiac.Fixtures.Table :pm-realtime="reload" />|)

      assert message =~ "put it beside a `:pm-read`"
    end

    test "beside a get, the record follows its own changes; a create is not its" do
      out =
        tsx(
          ~S"""
          <div :pm-get="batch <- Brew.Batch.read where id == {id}" :pm-realtime="update replace, destroy remove">
            {batch.batch_number}
          </div>
          """,
          id: :id
        )

      setup = Enum.join(out.setup, "\n")
      assert setup =~ "pyroCreateGet<"
      assert setup =~ ~s|  realtime: { update: "replace", destroy: "remove" },|
      assert setup =~ ~s|  channel: "template",|

      assert [message] =
               messages(
                 ~S"""
                 <div :pm-get="batch <- Brew.Batch.read where id == {id}" :pm-realtime="create prepend">
                   {batch.batch_number}
                 </div>
                 """,
                 id: :id
               )

      assert message =~ "A `:pm-get` follows its own record, which a create is not"
    end
  end

  describe "`:pm-presence`" do
    test "fills the collection and the label with the other users on the record" do
      out =
        tsx(~S"""
        <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read">
          <:row :let={b}><PyroManiac.Fixtures.Stack :pm-presence={b} /></:row>
        </PyroManiac.Fixtures.Table>
        """)

      assert ~s|pyroFollowPresence("template", "PyroManiac.Fixtures.Brew.Batch");| in out.setup

      assert Enum.join(out.imports, "\n") =~
               ~s|import { createRead as pyroCreateRead, followPresence as pyroFollowPresence, pyroManiacPresence, pyroManiacPresent } from "pyro-maniac-solid";|

      assert out.jsx =~
               ~s|<Show when={pyroManiacPresent("template", "PyroManiac.Fixtures.Brew.Batch", b.id)}>|

      assert out.jsx =~
               ~s|users={pyroManiacPresence("template", "PyroManiac.Fixtures.Brew.Batch", b.id).users}|

      assert out.jsx =~
               ~s|label={pyroManiacPresence("template", "PyroManiac.Fixtures.Brew.Batch", b.id).label}|
    end

    test "on the record of a get, the user is on it too" do
      out =
        tsx(
          ~S"""
          <div :pm-get="batch <- Brew.Batch.read where id == {id}">
            <PyroManiac.Fixtures.Stack :pm-presence={batch} label="Here too" />
          </div>
          """,
          id: :id
        )

      assert ~s|pyroTrackPresence("template", "PyroManiac.Fixtures.Brew.Batch", () => batch.id);| in out.setup

      refute out.jsx =~
               "pyroManiacPresence(\"template\", \"PyroManiac.Fixtures.Brew.Batch\", batch.id).label"

      assert out.jsx =~ ~s|label={pyroManiacT("Here too")}|
    end

    test "`:page`: the other users on the page, and the user is on it" do
      out =
        tsx(~S"""
        <div>
          <PyroManiac.Fixtures.Stack :pm-presence={:page} />
          <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read" />
        </div>
        """)

      assert ~s|pyroFollowPage("template");| in out.setup
      assert Enum.any?(out.setup, &(&1 =~ "pyroCreateRead<"))

      assert Enum.join(out.imports, "\n") =~
               ~s|import { followPage as pyroFollowPage, pyroManiacPagePresence, pyroManiacPagePresent, createRead as pyroCreateRead } from "pyro-maniac-solid";|

      assert out.jsx =~ ~s|<Show when={pyroManiacPagePresent("template")}>|
      assert out.jsx =~ ~s|users={pyroManiacPagePresence("template").users}|
      assert out.jsx =~ ~s|label={pyroManiacPagePresence("template").label}|
    end

    test "first in the template, it writes the setup of the list values too" do
      out =
        tsx(~S"""
        <div>
          <PyroManiac.Fixtures.Stack :pm-presence={:page} />
          <PyroManiac.Fixtures.Switch label="Views" :pm-bind="view"><PyroManiac.Fixtures.Tab value="a">A</PyroManiac.Fixtures.Tab></PyroManiac.Fixtures.Switch>
          <p :if={view == "a"}>A</p>
        </div>
        """)

      assert Enum.any?(out.setup, &(&1 =~ "const view = pyroCreateChoiceValue("))
    end

    test "errors" do
      assert [message] =
               messages(~S|<PyroManiac.Fixtures.Stack :pm-presence={name} />|, name: :string)

      assert message =~ "`:pm-presence` takes a record of a resource"

      assert [message] =
               messages(
                 ~S"""
                 <div :pm-get="batch <- Brew.Batch.read where id == {id}">
                   <PyroManiac.Fixtures.Box :pm-presence={batch} />
                 </div>
                 """,
                 id: :id
               )

      assert message =~ "Box declares no `collection`"

      assert [message] =
               messages(
                 ~S"""
                 <div :pm-get="batch <- Brew.Batch.read where id == {id}">
                   <PyroManiac.Fixtures.Stack :pm-presence={batch} users={[]} label="x" />
                 </div>
                 """,
                 id: :id
               )

      assert message =~ "`:pm-presence` fills `users`"
    end
  end

  describe "`:pm-navigation`" do
    test "fills the shell's `nav` slot with the navigation" do
      out =
        tsx(~S"""
        <PyroManiac.Fixtures.Shell :pm-navigation={BreweryWeb.Navigation}><p>Page</p></PyroManiac.Fixtures.Shell>
        """)

      assert ~s|import { PyroManiacNavigation } from "pyro-maniac-solid";| in out.imports
      assert out.jsx =~ ~s|<PyroManiacNavigation navigation="BreweryWeb.Navigation" />|
    end

    test "keeps the phone menu of a shell that has one (`menu_open`)" do
      out =
        tsx(~S"""
        <PyroManiac.Fixtures.PhoneShell :pm-navigation={BreweryWeb.Navigation}><p>Page</p></PyroManiac.Fixtures.PhoneShell>
        """)

      assert ~s|import { PyroManiacNavigation, createShellMenu as pyroCreateShellMenu } from "pyro-maniac-solid";| in out.imports

      assert "const pyroManiacMenuL1C33 = pyroCreateShellMenu();" in out.setup
      assert out.jsx =~ "menuOpen={pyroManiacMenuL1C33.open()}"
      assert out.jsx =~ "onOpenMenu={pyroManiacMenuL1C33.on().open}"
      assert out.jsx =~ "onCloseMenu={pyroManiacMenuL1C33.on().close}"

      # The template keeps it itself.
      out =
        tsx(
          ~S|<PyroManiac.Fixtures.PhoneShell :pm-navigation={BreweryWeb.Navigation} menu_open={true}><p>Page</p></PyroManiac.Fixtures.PhoneShell>|
        )

      refute Enum.any?(out.setup, &(&1 =~ "createShellMenu"))
    end

    test "errors" do
      assert [message] =
               messages(
                 ~S|<PyroManiac.Fixtures.Shell :pm-navigation={PyroManiac.Fixtures.Brew}></PyroManiac.Fixtures.Shell>|
               )

      assert message =~ "is not a navigation"

      assert [message] =
               messages(
                 ~S|<PyroManiac.Fixtures.Stack :pm-navigation={BreweryWeb.Navigation} label="x" />|
               )

      assert message =~ "Stack has no `nav` slot"
    end
  end

  describe "`:pm-palette-toggle`" do
    test "a button toggles the navigation's palette, and shows while it is there" do
      out =
        tsx(~S"""
        <PyroManiac.Fixtures.Button :pm-palette-toggle={BreweryWeb.Navigation}>Palette</PyroManiac.Fixtures.Button>
        """)

      assert Enum.any?(out.imports, &(&1 =~ "pyroManiacPaletteToggle"))
      assert out.jsx =~ ~s|<Show when={pyroManiacPaletteReady("BreweryWeb.Navigation")}>|
      assert out.jsx =~ ~s|onClick={pyroManiacPaletteToggle("BreweryWeb.Navigation")}|
    end

    test "errors" do
      assert [message] =
               messages(
                 ~S|<PyroManiac.Fixtures.Button :pm-palette-toggle={PyroManiac.Fixtures.Brew}>x</PyroManiac.Fixtures.Button>|
               )

      assert message =~ "is not a navigation"

      assert [message] =
               messages(
                 ~S|<PyroManiac.Fixtures.Stack :pm-palette-toggle={BreweryWeb.Navigation} label="x" />|
               )

      assert message =~ "Stack has no `click` event"
    end
  end

  test "a read with `:pm-realtime` follows its resource on the component's channel" do
    out =
      tsx(~S"""
      <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read" :pm-realtime="create prepend, destroy remove" />
      """)

    assert ~s|  realtime: { create: "prepend", destroy: "remove" },| in out.setup
    assert ~s|  channel: "template",| in out.setup

    out =
      tsx(~S"""
      <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read" :pm-realtime="reload" />
      """)

    assert "  realtime: { reload: true }," in out.setup

    out =
      tsx(~S"""
      <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read" :pm-realtime="notify" />
      """)

    assert "  realtime: { notify: true }," in out.setup
    assert ~s|  channel: "template",| in out.setup

    out =
      tsx(~S"""
      <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read" :pm-realtime="create notify, destroy remove" />
      """)

    assert ~s|  realtime: { create: "notify", destroy: "remove" },| in out.setup
    _ = Brew
  end
end
