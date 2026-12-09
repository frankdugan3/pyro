defmodule Pyro.TestApp.Extension do
  @moduledoc false
  # `:app-source={list}` on a nested component passes the list as its `items`
  # (an attribute that `check` adds), for the typing of the slot's `:let`
  # from the list.
  use Pyro.Template.Extension

  @impl true
  def prefix, do: "app"

  alias Pyro.Template.Component

  @impl true
  def directives, do: [source: [on: [:component], doc: "Passes the items."]]

  @impl true
  def check(%Directive{name: :source, value: %Expr{} = e}, %Component{} = node, _env) do
    attr = %Attr{name: "items", value: e, line: e.line, column: e.column}
    {:ok, %{node | attrs: node.attrs ++ [attr]}}
  end

  def check(_directive, node, _env), do: {:ok, node}

  @impl true
  def lower(_target, %Directive{name: :source}, node, _ctx), do: %{node: node}
  def lower(_target, _directive, _node, _ctx), do: :unsupported
end
