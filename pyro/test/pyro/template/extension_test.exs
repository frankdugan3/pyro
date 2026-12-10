defmodule Pyro.Template.ExtensionTest do
  # The template extension API (`Pyro.Template.Extension`,
  # `Pyro.Template.Syntax`) with the test extension `Pyro.Test.Extension`:
  # `:t-greet={...}`, `:t-as="name"`, `:t-keymap="..."` and `:t-loud`.
  use ExUnit.Case, async: true

  alias Pyro.Dsl.Error
  alias Pyro.Template.{Attr, Component, Directive, Element, Expr, Extension, Parser, Types}

  @ext [Pyro.Test.Extension]
  @design Path.expand("../../support/design.json", __DIR__)

  setup {Pyro.Test.DslError, :expect_tagged_code}

  defp parse(source, opts \\ []), do: Parser.parse(source, [extensions: @ext] ++ opts)

  defp check(source, props \\ []) do
    {:ok, nodes} = parse(source)
    env = Types.standalone_env(props: props, extensions: @ext, component: &component/1)
    Types.check(nodes, env)
  end

  defp messages({_nodes, errors}), do: Enum.map(errors, & &1.message)

  defp component(module),
    do: if(Pyro.Component.component?(module), do: Pyro.Component.Info.ir(module))

  # Compiles a component with the test extension; the `component` body
  # starts on line 6 of the file, indented by 4 columns.
  defp compile(body) do
    name = "Pyro.ExtensionTest.C#{System.unique_integer([:positive])}"

    source = """
    defmodule #{name} do
      use Pyro.Component, design: #{inspect(@design)}, template_extensions: [Pyro.Test.Extension]

      component :c do
        description "C."
    #{body}
      end
    end
    """

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      result =
        try do
          [{module, _} | _] = Code.compile_string(source, "extension_test.ex")
          {:ok, module}
        rescue
          e in Spark.Error.DslError -> {:error, Pyro.Test.DslError.assert_tagged_code(e)}
        end

      send(self(), {:result, result})
    end)

    receive do
      {:result, result} -> result
    end
  end

  defp at(error), do: {Error.anno_line(error.location), Error.anno_column(error.location)}

  describe "parsing" do
    test "directives go in the node's `ext`, parsed by their syntax" do
      {:ok, [%Element{ext: [keymap, loud]} = div | _]} =
        parse(~S"""
        <div :t-keymap="Enter -> 1  # Go {noun}" :t-loud>
          <Pyro.Exemplars.Leaf :t-greet={name} :t-as="count" />
        </div>
        """)

      assert %Directive{name: :keymap, extension: Pyro.Test.Extension, line: 1, column: 6} =
               keymap

      assert keymap.raw == "Enter -> 1  # Go {noun}"

      assert [%{keys: "Enter", action: %Expr{source: "1"}, help: [{:text, "Go "}, {:expr, noun}]}] =
               keymap.value.entries

      assert {noun.source, noun.line, noun.column} == {"noun", 1, 35}
      assert %Directive{name: :loud, value: true, raw: nil} = loud

      [%Component{ext: [greet, as]}] = for %Component{} = c <- div.children, do: c
      assert %Directive{name: :greet, value: %Expr{source: "name"}, raw: "name"} = greet
      assert %Directive{name: :as, value: :count, raw: "count"} = as
    end

    test "a quoted attribute records where its text starts" do
      {:ok, [%Element{attrs: [a, b]}]} = Parser.parse(~s(<i\n  title="x" data-a='y"z' />))
      assert %Attr{value_line: 2, value_column: 10, quote: "\""} = a
      assert %Attr{value: {:string, ~s(y"z)}, value_line: 2, value_column: 21, quote: "'"} = b
    end

    test "a slot entry takes the directives that go on slot entries" do
      {:ok, [%Component{slots: [entry]}]} =
        parse(~S(<Badge label="x"><:leading :t-as="n">{n}</:leading></Badge>))

      assert [%Directive{name: :as, value: :n}] = entry.ext

      assert {:error, [%{message: "`:t-greet` goes on a nested component."}]} =
               parse(~S(<Badge><:leading :t-greet={x}>a</:leading></Badge>))

      # The attributes of an entry of a slot with entries; the types check them.
      assert {:ok, [%Component{slots: [%{attrs: [%Attr{name: "title"}]}]}]} =
               parse(~S(<Badge><:leading title="x">a</:leading></Badge>))
    end

    test "a directive goes where its extension says, with the value its syntax takes" do
      assert {:error, errors} =
               parse(~S"""
               <div :t-greet={x} :t-loud={x} :t-keymap={x}><b :t-greet="x" /></div>
               <.frag :t-as="n" />
               """)

      assert errors == [
               %{line: 1, column: 19, message: "`:t-loud` takes no value: `<div :t-loud>`."},
               %{
                 line: 1,
                 column: 31,
                 message: ~s(`:t-keymap` takes quoted text: `:t-keymap="..."`.)
               },
               %{
                 line: 1,
                 column: 48,
                 message: "`:t-greet` takes an expression: `:t-greet={...}`."
               },
               %{line: 1, column: 6, message: "`:t-greet` goes on a nested component."},
               %{
                 line: 2,
                 column: 8,
                 message: "`:t-as` goes on an element or a nested component or a slot entry."
               }
             ]
    end

    test "an unknown directive names the extensions, or how to add one" do
      assert {:error, [%{message: with}]} = parse(~S(<b :nope>x</b>))

      assert with =~
               "`:nope` is not a Pyro attribute. They are `:if`, `:else`, `:for`, `:key`, `:let`, `:part`, `:concept`, `:tag`, `:keep`, `:sr-only`, `:no-format` and `:on-<event>`, and those of the template's extensions (Pyro.Test.Extension)."

      assert {:error, [%{message: without}]} = Parser.parse(~S(<b :t-greet={x}>x</b>))

      assert without =~
               "; a template extension adds others (`use Pyro.Component, template_extensions: [...]`)."
    end

    test "an unknown directive suggests the closest, of Pyro's and of the extensions" do
      assert {:error, [%{message: typo}]} = parse(~S(<b :t-gret={x}>x</b>))
      assert typo =~ "`:t-gret` is not a Pyro attribute."
      assert typo =~ "Did you mean:\n    * `:t-greet`"

      assert {:error, [%{message: core}]} = parse(~S(<b :fro={x <- xs}>x</b>))
      assert core =~ "Did you mean:\n    * `:for`"

      assert {:error, [%{message: builtin}]} = parse(~S|<b :kyes="Enter -> go()">x</b>|)
      assert builtin =~ "* `:keys`"

      assert {:error, [%{message: none}]} = parse(~S(<b :zzzzzz>x</b>))
      refute none =~ "Did you mean"
    end

    test "a module that is not an extension is an error" do
      assert_raise ArgumentError,
                   "String is not a template extension: it has no `directives/0` (see Pyro.Template.Extension).",
                   fn -> Parser.parse(~S(<b :x>y</b>), extensions: [String]) end
    end

    test "errors in holes and in place point at their character, through heredoc indentation" do
      {:error, errors} =
        parse(
          ~S"""
          <div :t-keymap="
            PageDown -> count +  # Next {noun}
            PageUp -> 1  # Previous {noun)}
            Home -> 1  # {}
            End -> 1  # {noun
          ">
          </div>
          """,
          line: 10,
          column: 7,
          indentation: 4
        )

      assert errors == [
               %{line: 12, column: 36, message: "Expression syntax: unexpected token: )"},
               %{
                 line: 13,
                 column: 20,
                 message: "`{}` is empty. Put an expression in it, or remove it."
               },
               %{line: 14, column: 19, message: "This `{` has no matching `}`."}
             ]

      {:error, [error]} =
        parse(~S"""
        <div :t-keymap="
          PageDown -> count +  # Next
        ">
        </div>
        """)

      assert error.line == 2
      assert error.message =~ "Expression syntax: syntax error"
    end

    test "the errors of a syntax module point where it says" do
      assert {:error,
              [%{line: 1, column: 13, message: "`9lives` is not a name: use snake_case."}]} =
               parse(~S(<b :t-as="  9lives">x</b>))

      assert {:error,
              [%{line: 2, column: 3, message: "A keymap line is `Keys -> action  # help`."}]} =
               parse("<b :t-keymap=\"\n  Enter\n\">x</b>")

      assert {:error, [%{line: 1, column: 24, message: "A `{...}` goes in the help, after `#`."}]} =
               parse(~S(<b :t-keymap="Enter -> {x}">y</b>))

      assert {:error, [%{message: "`:t-as` takes one name."}]} = parse(~S(<b :t-as="a{b}">x</b>))

      # An expression in place that is not there.
      assert {:error, [%{line: 1, column: 23, message: "An expression is missing here."}]} =
               parse(~S(<b :t-keymap="Enter -> # Go">y</b>))
    end

    test "a template error in a component points at the hole in the file" do
      {:error, e} =
        compile(~S'''
            template ~PYRO"""
            <div :t-keymap="
              Enter -> 1  # Go {noun)}
            ">x</div>
            """
        ''')

      assert e.message =~ "Expression syntax: unexpected token: )"
      assert at(e) == {8, 29}
    end
  end

  describe "checking" do
    test "template-wide bindings are typed everywhere, before their declaration too" do
      {[%Element{children: [b | _]} | _], []} =
        check(
          ~S"""
          <div><b>{count}</b><Pyro.Exemplars.Leaf :t-greet={name} :t-as="count" /></div>
          """,
          name: :string
        )

      assert %Element{children: [%Expr{typed: {:var, :integer, :count}}]} = b
    end

    test "a binding that repeats, or takes a prop's or a reserved name, is an error" do
      assert messages(check(~S(<b :t-as="n">x</b><i :t-as="n">y</i>))) == [
               "`n` is declared twice."
             ]

      assert messages(check(~S(<b :t-as="name">x</b>), name: :string)) == [
               "Pyro.Test.Extension binds `name` in the whole template, but it is a prop of the component. Give one of them another name."
             ]

      assert [message] = messages(check(~S(<b :t-as="pyro_props">x</b>)))

      assert message =~
               "Pyro.Test.Extension binds `pyro_props`: `pyro_props` is a name of the generated Solid code"

      # The Solid output's own locals have a `pyro` prefix: `props` is free.
      assert messages(check(~S(<b :t-as="props">x</b>))) == []
    end

    test "check rewrites a node: `:t-greet` fills the leaf's `text`, which Pyro types" do
      {[%Component{attrs: [text]}], []} =
        check(~S(<Pyro.Exemplars.Leaf :t-greet={name} />), name: :string)

      assert %Attr{name: "text", value: %Expr{typed: {:op, :string, :concat, _}}} = text

      assert messages(check(~S(<Pyro.Exemplars.Leaf :t-greet={1} />))) == [
               "`:t-greet` takes a string: it is integer."
             ]

      assert messages(check(~S(<Pyro.Exemplars.Leaf text="x" :t-greet={name} />), name: :string)) ==
               ["`:t-greet` fills `text`; remove `text=...`."]

      assert [message] = messages(check(~S(<Pyro.Exemplars.Leaf :t-greet={nope} />)))
      assert message =~ "`nope` is not a prop of the component."
    end

    # A field that only a directive's hole reads is read too: a read of the
    # record loads it.
    test "the reads of a template include its directives' typed holes" do
      {nodes, []} =
        check(~S(<b :t-keymap="Enter -> 1  # Go {batch.name}">x</b>),
          batch: {:map, [id: :string, name: :string]}
        )

      assert Types.reads(nodes, {:var, :batch}) == [[:name]]
    end

    test "check types a syntax's holes, and binds names for the subtree" do
      {[%Element{ext: [keymap]}], []} =
        check(~S(<b :t-keymap="Enter -> 1  # Go {noun}">x</b>), noun: :string)

      assert [%{action: %Expr{typed: {:lit, :integer, 1}}, help: [_, {:expr, noun}]}] =
               keymap.value.entries

      assert noun.typed == {:var, :string, :noun}

      assert messages(check(~S(<b :t-keymap="Enter -> 1  # Go {count}">x</b>), count: :integer)) ==
               ["`{count}` in a keymap's help is not a string: it is integer."]

      {[%Element{attrs: [loud], children: [%Expr{typed: typed}]}], []} =
        check(~S(<b :t-loud>{level}</b>))

      assert loud.name == "data-loud"
      assert typed == {:param, :integer, :level}
      assert [_] = messages(check(~S(<i><b :t-loud /> {level}</i>)))
    end
  end

  describe "lowering" do
    test "LiveView lowers what the extension lowers, and says what it does not" do
      {nodes, []} = check(~S(<Pyro.Exemplars.Leaf :t-greet={name} />), name: :string)

      assert Pyro.Emitter.LiveView.template_heex(nodes, props: [name: :string]) =~
               ~S|text={"Hello, " <> @name}|

      {nodes, []} = check(~S(<b :t-as="count">{count}</b>))

      e =
        assert_raise Spark.Error.DslError, fn ->
          Pyro.Emitter.LiveView.template_heex(nodes, [])
        end

      assert Exception.message(e) =~
               "the directive `:t-as` of Pyro.Test.Extension cannot be lowered to LiveView: the extension has no LiveView lowering."
    end

    @tag dsl_error: :template_target
    test "a library component with a directive that LiveView cannot lower is an error" do
      lib = Pyro.Test.Conformance.library([Pyro.Exemplars.Leaf, Pyro.Exemplars.WithExtension])

      e =
        assert_raise Spark.Error.DslError, fn -> Pyro.Emitter.LiveView.emit(lib, []) end

      Pyro.Test.DslError.assert_tagged_code(e)

      assert e.message =~
               "the directive `:t-keymap` of Pyro.Test.Extension cannot be lowered to LiveView"

      assert e.message =~ "give it a `lower(:live_view, directive, node, ctx)` clause"
      assert at(e) == {19, 10}
    end

    test "a lowering with keys its target does not take is an error" do
      defmodule Bad do
        @moduledoc false
        use Pyro.Template.Extension

        @impl true
        def prefix, do: "bad"
        @impl true
        def directives, do: [bad: [syntax: :flag]]
        @impl true
        def lower(_target, _directive, _node, _ctx), do: %{setup: ["x"]}
      end

      {:ok, nodes} = Parser.parse(~S(<b :bad-bad>x</b>), extensions: [Bad])

      assert_raise ArgumentError,
                   "Pyro.Template.ExtensionTest.Bad.lower(:live_view, ...) for `:bad-bad` returned [:setup]; a LiveView lowering gives only `:node`.",
                   fn -> Extension.lower(nodes, :live_view, %{}) end
    end

    test "imports of one module merge into one line" do
      assert Extension.merge_imports([
               ~s(import { For, Show } from "solid-js";),
               ~s(import type { JSX } from "@solidjs/web";),
               ~s(import { createSignal } from "solid-js";),
               ~s(import { Show } from "solid-js";),
               ~s(import type { JSX } from "@solidjs/web";)
             ]) == [
               ~s(import { For, Show, createSignal } from "solid-js";),
               ~s(import type { JSX } from "@solidjs/web";)
             ]
    end
  end

  describe "formatting" do
    defp format(source, opts \\ [template_extensions: @ext]),
      do: Pyro.Formatter.Template.format(source, opts)

    test "a custom syntax's value is written by its syntax, indented under the attribute" do
      source = ~S"""
      <div class="a" :t-keymap="
              PageDown -> count + 1 # Next {noun}
          Shift+PageDown ->   count +   10   #   Far
      " :t-as="  count  ">
        <b :t-keymap="Enter -> 1">x</b>
      </div>
      """

      formatted = ~S"""
      <div
        class="a"
        :t-keymap="
          PageDown       -> count + 1   # Next {noun}
          Shift+PageDown -> count + 10  # Far
        "
        :t-as="count"
      >
        <b :t-keymap="Enter -> 1">x</b>
      </div>
      """

      assert format(source) == formatted
      assert format(formatted) == formatted

      assert format(~S(<b :t-keymap="Enter -> 1  # Go">x</b>)) ==
               ~S(<b :t-keymap="Enter -> 1  # Go">x</b>)
    end

    test "unknown extensions and values that do not parse stay as written" do
      source = "<div :t-keymap=\"\n  PageDown ->  count + 1\n\">x</div>\n"
      assert format(source, []) == source
      assert format("<b :t-keymap=\"Enter\">x</b>\n") == "<b :t-keymap=\"Enter\">x</b>\n"
      assert format(~s(<b :read='a == "b"'>x</b>\n), []) == ~s(<b :read='a == "b"'>x</b>\n)
    end
  end

  describe "highlighting" do
    defp scoped(source, opts) do
      for {start, stop, scope} <- Pyro.Template.Highlight.tokens(source, opts),
          do: {binary_part(source, start, stop - start), scope}
    end

    test "a custom syntax's value is highlighted by its syntax, its holes as Elixir" do
      source = ~S|<b :t-keymap="Shift+Enter -> go(1)  # Go {noun}">x</b>|

      assert scoped(source, extensions: @ext) == [
               {"<", "tag.delimiter"},
               {"b", "tag"},
               {":t-keymap", "keyword.directive"},
               {"=", "operator"},
               {~s("), "string"},
               {"Shift", "constant"},
               {"+", "operator"},
               {"Enter", "constant"},
               {"->", "operator"},
               {"go(1)", :elixir},
               {"# Go ", "comment"},
               {"{", "punctuation.special"},
               {"noun", :elixir},
               {"}", "punctuation.special"},
               {~s("), "string"},
               {">", "tag.delimiter"},
               {"</", "tag.delimiter"},
               {"b", "tag"},
               {">", "tag.delimiter"}
             ]

      assert scoped(source, []) |> Enum.at(4) ==
               {~s|"Shift+Enter -> go(1)  # Go {noun}"|, "string"}
    end

    test "a value being typed still highlights" do
      source = ~S(<b :t-keymap="Enter -> {x)

      assert scoped(source, extensions: @ext) == [
               {"<", "tag.delimiter"},
               {"b", "tag"},
               {":t-keymap", "keyword.directive"},
               {"=", "operator"},
               {~s("), "string"},
               {"Enter", "constant"},
               {"->", "operator"},
               {"{", "punctuation.special"},
               {"x", :elixir}
             ]
    end
  end
end
