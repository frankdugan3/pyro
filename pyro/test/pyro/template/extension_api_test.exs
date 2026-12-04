defmodule Pyro.Template.ExtensionApiTest.Ext do
  @moduledoc false
  # An extension for the parts of the API that `Pyro.Test.Extension` does
  # not use:
  #
  #   * `:fill` on a component fails, but fills `text` so that Pyro adds no
  #     error of its own (`{:error, errors, node}`);
  #   * `:mark` on a slot entry names the entry's component (`env.parent`);
  #   * `:named` binds, in the whole template, the short name of the module
  #     of its node (`prepare/2` gets the nodes);
  #   * `:hide` wraps its node in an `If` when it lowers;
  #   * `:mod={...}` keeps its expression, whose aliases the parser expanded;
  #   * `:ask="..."` is a text (`text: true`);
  #   * `ping(...)` in an `:on-*` is claimed (`handlers/0`): it reaches
  #     `check` as a directive with its event.
  use Pyro.Template.Extension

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

    {:error, [%{line: d.line, column: d.column, message: "`:fill` failed."}],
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
    {_nodes, errors} = check(~S(<Pyro.Exemplars.Leaf :fill />))
    assert Enum.map(errors, & &1.message) == ["`:fill` failed."]
  end

  test "the check of a slot entry gets the entry's component as `env.parent`" do
    {_nodes, errors} =
      check(
        ~S(<Pyro.Exemplars.Entries><:col id="a" label="A" :mark>x</:col></Pyro.Exemplars.Entries>)
      )

    assert Enum.map(errors, & &1.message) == ["in Pyro.Exemplars.Entries"]
  end

  test "prepare gets each directive with its node" do
    assert {_nodes, []} = check(~S(<Pyro.Exemplars.Leaf :named text={leaf} />))
    assert {_nodes, [_]} = check(~S(<Pyro.Exemplars.Leaf text={leaf} />))
  end

  test "a lowering may wrap its node, whose children it still lowers" do
    {:ok, nodes} = Parser.parse(~S(<div :hide><p :hide>x</p></div>), extensions: @ext)

    assert {[%If{then: %Element{tag: "div", children: [%If{then: %Element{tag: "p"}}]}}], _} =
             Extension.lower(nodes, :solid, %{})
  end

  test "an extension claims the `:on-*` handlers of its calls, as directives" do
    # `emit` stays Pyro's: its error is Pyro's own.
    {[%Element{on: on, ext: [d]}], [%{message: "`emit(:x)` names no declared event." <> _}]} =
      check(~S[<button :on-click={ping(1)} :on-focus={emit(:x)}>x</button>])

    assert [{"focus", _}] = on
    assert %Directive{name: :"on-click", handler: "click", raw: "ping(1)"} = d
    assert d.extension == Pyro.Template.ExtensionApiTest.Ext

    {_nodes, errors} = check(~S[<button :on-fail={ping(2)}>x</button>])
    assert Enum.map(errors, & &1.message) == ["claimed on-fail"]
  end

  test "the texts of a template: text content, text attributes and text directives" do
    {:ok, nodes} =
      Parser.parse(
        ~S"""
        <div title="Tip" class="wide" :ask="Move  it on?">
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
      Parser.parse(~S[<div :mod={f(Leaf)} />], extensions: @ext, env: __ENV__)

    assert raw == "f(Leaf)"
    assert {:f, _, [Pyro.Exemplars.Leaf]} = quoted
  end
end
