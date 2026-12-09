defmodule Pyro.Template.ExtensionApiTest.Ext do
  @moduledoc false
  # An extension for the parts of the API that `Pyro.Test.Extension` does
  # not use:
  #
  #   * `:api-fill` on a component fails, but fills `text` so that Pyro adds no
  #     error of its own (`{:error, errors, node}`);
  #   * `:api-mark` on a slot entry names the entry's component (`env.parent`);
  #   * `:api-named` binds, in the whole template, the short name of the module
  #     of its node (`prepare/2` gets the nodes);
  #   * `:api-hide` wraps its node in an `If` when it lowers;
  #   * `:api-mod={...}` keeps its expression, whose aliases the parser expanded;
  #   * `:api-ask="..."` is a text (`text: true`);
  #   * `api_ping(...)` in an `:on-*` is claimed (`handlers/0`): it reaches
  #     `check` as a directive with its event, its call `ping(...)`.
  use Pyro.Template.Extension

  @impl true
  def prefix, do: "api"

  alias Pyro.Template.{Component, Expr, If}

  @impl true
  def directives do
    [
      fill: [syntax: :flag, on: [:component], doc: "Fails, and fills `text`."],
      mark: [syntax: :flag, on: [:slot_entry], doc: "Names the entry's component."],
      named: [syntax: :flag, on: [:component], doc: "Binds the node's module name."],
      hide: [syntax: :flag, on: [:element], doc: "Hides the element."],
      mod: [on: [:element], doc: "A module."],
      ask: [syntax: :value, text: true, on: [:element], doc: "A question."]
    ]
  end

  @impl true
  def prepare(pairs, _env) do
    {:ok,
     for(
       {%Directive{name: :named}, %Component{module: module}} <- pairs,
       into: %{},
       do:
         {module |> Module.split() |> List.last() |> Macro.underscore() |> String.to_atom(),
          :string}
     )}
  end

  @impl true
  def check(%Directive{name: :fill} = d, node, _env) do
    attr = %Attr{
      name: "text",
      value: %Expr{quoted: "x", source: ~s("x"), line: d.line, column: d.column},
      line: d.line,
      column: d.column
    }

    {:error, [%{line: d.line, column: d.column, message: "`:api-fill` failed."}],
     %{node | attrs: node.attrs ++ [attr]}}
  end

  def check(%Directive{name: :mark} = d, _node, env) do
    {:error, [%{line: d.line, column: d.column, message: "in #{inspect(env.parent.module)}"}]}
  end

  def check(%Directive{handler: "fail"} = d, _node, _env) do
    {:error, [%{line: d.line, column: d.column, message: "claimed #{d.name}"}]}
  end

  def check(_directive, node, _env), do: {:ok, node}

  @impl true
  def handlers, do: [ping: [doc: "Pings."], emit: [doc: "Never claimed."]]

  @impl true
  def renamed,
    do: [
      {":fill", "`:fill` is now `:api-fill`."},
      {"pong", "`pong(...)` is now `api_ping(...)`."}
    ]

  @impl true
  def lower(:solid, %Directive{name: :hide}, node, _ctx) do
    condition = %Expr{quoted: false, source: "false", typed: {:lit, :boolean, false}}
    %{node: %If{condition: condition, then: node}}
  end

  def lower(_target, _directive, node, _ctx), do: %{node: node}
end

defmodule Pyro.Template.ExtensionApiTest do
  use ExUnit.Case, async: true

  alias Pyro.Template.{Directive, Element, Expr, Extension, If, Parser, Types}

  @ext [Pyro.Template.ExtensionApiTest.Ext]

  defp check(source) do
    {:ok, nodes} = Parser.parse(source, extensions: @ext)
    env = Types.standalone_env(extensions: @ext, component: &Pyro.Component.Info.ir/1)
    Types.check(nodes, env)
  end

  test "a check that fails with its node: Pyro checks that node, with no errors of its own" do
    {_nodes, errors} = check(~S(<Pyro.Exemplars.Leaf :api-fill />))
    assert Enum.map(errors, & &1.message) == ["`:api-fill` failed."]
  end

  test "the check of a slot entry gets the entry's component as `env.parent`" do
    {_nodes, errors} =
      check(
        ~S(<Pyro.Exemplars.Entries><:col id="a" label="A" :api-mark>x</:col></Pyro.Exemplars.Entries>)
      )

    assert Enum.map(errors, & &1.message) == ["in Pyro.Exemplars.Entries"]
  end

  test "prepare gets each directive with its node" do
    assert {_nodes, []} = check(~S(<Pyro.Exemplars.Leaf :api-named text={leaf} />))
    assert {_nodes, [_]} = check(~S(<Pyro.Exemplars.Leaf text={leaf} />))
  end

  test "a lowering may wrap its node, whose children it still lowers" do
    {:ok, nodes} = Parser.parse(~S(<div :api-hide><p :api-hide>x</p></div>), extensions: @ext)

    assert {[%If{then: %Element{tag: "div", children: [%If{then: %Element{tag: "p"}}]}}], _} =
             Extension.lower(nodes, :solid, %{})
  end

  test "an extension claims the `:on-*` handlers of its calls, as directives" do
    # `emit` stays Pyro's: its error is Pyro's own.
    {[%Element{on: on, ext: [d]}], [%{message: "`emit(:x)` names no declared event." <> _}]} =
      check(~S[<button :on-click={api_ping(1)} :on-focus={emit(:x)}>x</button>])

    assert [{"focus", _}] = on
    assert %Directive{name: :"on-click", handler: "click", raw: "api_ping(1)"} = d
    assert {:ping, _, [1]} = d.value.quoted
    assert d.extension == Pyro.Template.ExtensionApiTest.Ext

    {_nodes, errors} = check(~S[<button :on-fail={api_ping(2)}>x</button>])
    assert Enum.map(errors, & &1.message) == ["claimed on-fail"]
  end

  test "the texts of a template: text content, text attributes and text directives" do
    {:ok, nodes} =
      Parser.parse(
        ~S"""
        <div title="Tip" class="wide" :api-ask="Move  it on?">
          Hello
          <Pyro.Exemplars.Leaf text="A leaf" size={:sm} />
          <Pyro.Exemplars.Entries><:col id="a" label="Name">x</:col></Pyro.Exemplars.Entries>
        </div>
        """,
        extensions: @ext
      )

    assert Extension.texts(nodes) == ["Tip", "Move it on?", "Hello", "A leaf", "Name", "x"]
  end

  test "the aliases of an expression directive are expanded by the template's module" do
    alias Pyro.Exemplars.Leaf, warn: false

    {:ok, [%Element{ext: [%Directive{value: %Expr{quoted: quoted}, raw: raw}]}]} =
      Parser.parse(~S[<div :api-mod={f(Leaf)} />], extensions: @ext, env: __ENV__)

    assert raw == "f(Leaf)"
    assert {:f, _, [Pyro.Exemplars.Leaf]} = quoted
  end

  describe "the prefix" do
    defmodule NoPrefix do
      @moduledoc false
      use Pyro.Template.Extension
      @impl true
      def directives, do: [x: [syntax: :flag]]
    end

    defmodule BadPrefix do
      @moduledoc false
      use Pyro.Template.Extension
      @impl true
      def prefix, do: "Pm-1"
      @impl true
      def directives, do: [x: [syntax: :flag]]
    end

    defmodule SamePrefix do
      @moduledoc false
      use Pyro.Template.Extension
      @impl true
      def prefix, do: "api"
      @impl true
      def directives, do: [x: [syntax: :flag]]
    end

    test "a directive is written with its extension's prefix, and keeps its bare name" do
      {:ok, [%Element{ext: [d]}]} = Parser.parse(~S(<div :api-hide />), extensions: @ext)
      assert %Directive{name: :hide} = d
      assert Extension.attr_name(d) == ":api-hide"
      assert %{name: :hide, attr: "api-hide"} = Extension.spec(hd(@ext), :hide)

      assert {:error, [%{message: message}]} =
               Parser.parse(~S(<div :hide />), extensions: @ext)

      assert message =~ "`:hide` is not a Pyro attribute."
      # The bare name finds the prefixed one.
      assert message =~ "Did you mean:\n    * `:api-hide`"
    end

    test "Pyro's own directives built on the API have no prefix" do
      assert {Pyro.Keys.Extension, %{name: :keys, attr: "keys"}} =
               Extension.lookup(@ext, "keys")
    end

    test "an extension without a prefix, or with a bad one, is an error" do
      assert_raise ArgumentError, ~r/has no `prefix\/0`/, fn ->
        Parser.parse(~S(<b :x>y</b>), extensions: [NoPrefix])
      end

      assert_raise ArgumentError, ~r/a prefix is lower-case letters/, fn ->
        Parser.parse(~S(<b :x>y</b>), extensions: [BadPrefix])
      end
    end

    test "two extensions with one prefix are an error" do
      assert_raise ArgumentError, ~r/have the same prefix, "api"/, fn ->
        Parser.parse(~S(<b :api-x>y</b>), extensions: @ext ++ [SamePrefix])
      end
    end

    test "an old name that the extension renamed says what it became" do
      assert {:error, [%{message: "`:fill` is now `:api-fill`."}]} =
               Parser.parse(~S(<Pyro.Exemplars.Leaf :fill />), extensions: @ext)

      {_nodes, errors} = check(~S[<button :on-click={pong(1)}>x</button>])
      assert "`pong(...)` is now `api_ping(...)`." in Enum.map(errors, & &1.message)
    end

    test "a handler without the prefix is not claimed" do
      {[%Element{ext: []}], errors} = check(~S[<button :on-click={ping(1)}>x</button>])
      assert [_ | _] = errors
    end

    test "the functions of an extension are named with its prefix" do
      assert Extension.check_functions(hd(@ext), []) == :ok

      assert {:error, why} = Extension.check_functions(hd(@ext), [Pyro.Expr.Functions.Upcase])
      assert why =~ "are named with its prefix, `api_`: `upcase` (Pyro.Expr.Functions.Upcase)"
    end
  end
end
