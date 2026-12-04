defmodule Pyro.Template.KeysTest do
  # Pyro's own `:keys` and `:shortcut` (`Pyro.Keys.Extension`): the key
  # names, the two syntaxes (parse, format, highlight), their checks, and
  # the lowerings.
  use ExUnit.Case, async: true

  alias Pyro.Component.Info
  alias Pyro.Emitter.LiveView
  alias Pyro.Formatter.Template
  alias Pyro.Keys
  alias Pyro.Keys.KeymapSyntax
  alias Pyro.Template.{Highlight, Parser, Types}

  doctest Pyro.Keys

  describe "key names" do
    test "modifiers in order, letters upper case, names in their case" do
      {:ok, keys} = Keys.parse("shift+mod+pagedown | g b | ?")
      assert Keys.text(keys) == "Mod+Shift+PageDown | G B | ?"
      assert Keys.aria(keys) == "Control+Shift+PageDown ?"
    end

    test "an unknown name, a lone modifier and an empty alternative are errors" do
      assert {:error, message} = Keys.parse("PageDwn")
      assert message =~ "`PageDwn` is not a key name (did you mean `PageDown`?)"
      assert {:error, message} = Keys.parse("Shift")
      assert message =~ "ends with a modifier"
      assert {:error, message} = Keys.parse("Hyper+K")
      assert message =~ "`Hyper` in `Hyper+K` is not a modifier"
      assert {:error, message} = Keys.parse("N |")
      assert message =~ "empty alternative"
    end

    test "a printable key is one character without Ctrl, Meta, Alt or Mod" do
      {:ok, [[n], [mod_k], [shift_a], [enter]]} = Keys.parse("N | Mod+K | Shift+A | Enter")
      assert Keys.printable?(n)
      refute Keys.printable?(mod_k)
      assert Keys.printable?(shift_a)
      refute Keys.printable?(enter)
    end
  end

  describe "parsing" do
    test "a keymap: keys, a condition, an action in place, and help" do
      {:ok, [el | _]} =
        Parser.parse(~S"""
        <p :keys="
          # The days.
          PageDown | Shift+PageDown when open -> emit(:next, by: fn x -> x end)  # Next month
          Enter -> pick()
        ">x</p>
        """)

      [%{name: :keys, value: %{bindings: [a, b]}}] = el.ext
      assert a.text == "PageDown | Shift+PageDown"
      assert a.when.source == "open"
      assert a.action.source == "emit(:next, by: fn x -> x end)"
      assert {a.action.line, a.action.column} == {3, 42}
      assert a.help == "Next month"
      assert {b.text, b.help, b.when} == {"Enter", nil, nil}
    end

    test "a key on the element itself (`.self`)" do
      {:ok, [el]} = Parser.parse(~S[<p :keys="F2.self | Enter -> edit()  # Edit">x</p>])
      [%{name: :keys, value: %{bindings: [b]}}] = el.ext
      assert [[%{key: "F2", self: true}], [%{key: "Enter"} = enter]] = b.keys
      refute Map.has_key?(enter, :self)
      # The help and the component's keys name the keys alone.
      assert b.text == "F2 | Enter"
      assert KeymapSyntax.keys_text(b.keys) == "F2.self | Enter"
    end

    test "a command: an id, its keys, a label" do
      {:ok, [el]} = Parser.parse(~S[<a :shortcut="go_batches: G B | Mod+K  # Batches">x</a>])
      [%{name: :shortcut, value: s}] = el.ext
      assert {s.id, s.text, s.label} == {:go_batches, "G B | Mod+K", "Batches"}
    end

    test "errors point at their place" do
      assert {:error, [e]} = Parser.parse(~S|<p :keys="Enter emit(:x)">x</p>|)
      assert e.message == "A line of `:keys` is `Keys -> action  # help`."
      assert {:error, [e]} = Parser.parse(~S|<p :keys="G B -> emit(:x)">x</p>|)
      assert e.message =~ "is a sequence"
      assert {:error, [e]} = Parser.parse(~S|<p :shortcut="New: N">x</p>|)
      assert e.message =~ "`New` is not a command id"
      assert {:error, [e]} = Parser.parse(~S|<p :shortcut="new: Ctrl+">x</p>|)
      assert e.message =~ "has no key after its modifiers"
      assert {e.line, e.column} == {1, 20}
      assert {:error, [e]} = Parser.parse(~S|<p :shortcut="new">x</p>|)
      assert e.message =~ "`:shortcut` is `id: keys`"
    end
  end

  describe "formatting" do
    defp format(source), do: Template.format(source, [])

    test "a keymap's columns are aligned; a command is canonical" do
      source = ~S"""
      <div :keys="
           PageDown -> emit(:next)   # Next month
        shift+pagedown when   open -> emit(:next_year)  #  Next year
        Enter -> pick()
      " :shortcut="new_batch:  n">x</div>
      """

      formatted = ~S"""
      <div
        :keys="
          PageDown                 -> emit(:next)       # Next month
          Shift+PageDown when open -> emit(:next_year)  # Next year
          Enter                    -> pick()
        "
        :shortcut="new_batch: N"
      >
        x
      </div>
      """

      assert format(source) == formatted
      assert format(formatted) == formatted
    end

    test "`.self` and `|> pass()` stay as written" do
      formatted = ~S"""
      <ul :keys="
        enter.self      -> edit()
        Shift+ArrowDown -> pick()   |>   pass()
      ">
        x
      </ul>
      """

      assert format(formatted) =~ "Enter.self      -> edit()"
      assert format(formatted) =~ "Shift+ArrowDown -> pick() |> pass()"
    end
  end

  describe "highlighting" do
    defp scoped(source) do
      for {start, stop, scope} <- Highlight.tokens(source),
          do: {binary_part(source, start, stop - start), scope}
    end

    test "keys, operators, the condition and the action, the help" do
      tokens = scoped(~S[<p :keys="F2 | Enter when ok -> edit()  # Edit">x</p>])

      assert [
               {"F2", "constant"},
               {"|", "operator"},
               {"Enter", "constant"},
               {"when", "keyword"},
               {"ok", :elixir},
               {"->", "operator"},
               {"edit()", :elixir},
               {"# Edit", "comment"}
             ] = Enum.slice(tokens, 5, 8)

      tokens = scoped(~S|<p :shortcut="new: Mod+N  # New">x</p>|)

      assert [
               {"new", "variable"},
               {":", "punctuation.delimiter"},
               {"Mod", "constant"},
               {"+", "operator"},
               {"N", "constant"},
               {"# New", "comment"}
             ] = Enum.slice(tokens, 5, 6)
    end
  end

  describe "checking and lowering" do
    defp check(source, opts) do
      {:ok, nodes} = Parser.parse(source)
      Types.check(nodes, Types.standalone_env(opts))
    end

    test "a key's action is typed as a keydown handler" do
      {_nodes, [e]} = check(~S|<p :keys="Enter -> emit(:nope)">x</p>|, events: [:go])
      assert e.message =~ "`emit(:nope)` names no declared event"

      {_nodes, [e]} =
        check(~S|<p :keys="Enter -> emit(:go)" :on-keydown={emit(:go)}>x</p>|, events: [:go])

      assert e.message =~ "`:keys` and `:on-keydown` on one element"
    end

    test "`|> pass()` is a modifier of the key; other pipes are errors" do
      {[el], []} = check(~S{<p :keys="Enter -> emit(:go) |> pass()">x</p>}, events: [:go])

      assert [{"keydown", %{typed: {:emit, nil, :go}, modifiers: [{:keys, _, nil}, :pass]}}] =
               el.on

      {_nodes, [e]} =
        check(~S{<p :keys="Enter -> emit(:go) |> debounce(10)">x</p>}, events: [:go])

      assert e.message =~ "`|> pass()` lets the key go on"
    end

    test "keys on a component need a part and a native root" do
      composite = %Pyro.IR.Component{module: Acme.Box, name: :box, native_root: false}
      native = %{composite | native_root: true}

      check_with = fn ir, source ->
        resolve = fn _ -> ir end
        {:ok, nodes} = Parser.parse(source)

        {_nodes, errors} =
          Types.check(nodes, Types.standalone_env(component: resolve, events: [:go]))

        Enum.map(errors, & &1.message)
      end

      assert [message] = check_with.(native, ~S[<Box :keys="Enter -> emit(:go)" />])
      assert message =~ "needs a `:part`"

      assert [message] = check_with.(composite, ~S[<Box :part="b" :keys="Enter -> emit(:go)" />])
      assert message =~ "is `composite?`"

      assert [] = check_with.(native, ~S[<Box :part="b" :keys="Enter -> emit(:go)" />])
    end

    test "one command id has one set of keys" do
      {_nodes, [e]} =
        check(~S[<p :shortcut="a: N">x</p><p :shortcut="a: M">y</p>], [])

      assert e.message =~ "The command `a` has other keys at line 1 (`N`)"

      assert {_nodes, []} = check(~S[<p :shortcut="a: N">x</p><p :shortcut="a: N">y</p>], [])
    end

    test "a command whose key a component of the template takes is an error" do
      taken = fn shortcut ->
        {_nodes, errors} =
          check(
            ~s[<div><Pyro.Exemplars.WidgetKeys /><p :shortcut="#{shortcut}">x</p></div>],
            component: &Info.ir/1
          )

        for e <- errors, e.message =~ "is a key of", do: e.message
      end

      assert [message] = taken.("later: PageDown")

      assert message =~
               "`PageDown` is a key of Pyro.Exemplars.WidgetKeys (A month later): while the focus is in it, the key does not reach the command `later`"

      # Shift+InlineEnd is Shift with an arrow, either way.
      assert [_] = taken.("next: Shift+ArrowLeft")
      assert [] = taken.("new: N")
    end

    test "a component's keys: its directives', its template's and its components'" do
      keys = Info.ir(Pyro.Exemplars.WidgetKeys).keys
      assert %{keys: "Escape", help: "Close the list"} = hd(keys)
      assert Enum.any?(keys, &(&1.keys == "Delete | Backspace" and &1.help == nil))

      keys = Info.ir(Pyro.Exemplars.Rovings).keys
      assert Enum.any?(keys, &(&1.keys == "Ctrl+Home | Ctrl+End"))
    end

    test "LiveView lowers a command to its attributes, and keys only in a component's hook" do
      {nodes, []} = check(~S[<a href="/b" :shortcut="go: G B | Mod+K">x</a>], [])
      heex = LiveView.template_heex(nodes, [])
      assert heex =~ ~s(data-shortcut="go")
      assert heex =~ ~s(data-shortcut-keys="G B | Mod+K")
      assert heex =~ ~s(aria-keyshortcuts="Control+K")

      {nodes, []} = check(~S|<p :keys="Enter -> emit(:go)">x</p>|, events: [:go])

      e =
        assert_raise Spark.Error.DslError, fn ->
          LiveView.template_heex(nodes, [])
        end

      assert Exception.message(e) =~
               "the directive `:keys` of Pyro.Keys.Extension cannot be lowered to LiveView"
    end
  end
end
