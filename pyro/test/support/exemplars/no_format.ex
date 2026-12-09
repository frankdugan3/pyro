defmodule Pyro.Exemplars.NoFormat do
  @moduledoc false
  # `:no-format`: the content of the `pre` keeps its whitespace as written,
  # its runs of spaces and line breaks, around a nested element, an
  # expression, an entity, a void element and an `:if`/`:else` pair. The
  # paragraph beside it has the usual whitespace of HTML.
  use Pyro.Component, design: "../design.json"

  component :ex_no_format do
    description "Text as written."
    guide "An exemplar of `:no-format`."

    prop :name, :string, default: "world", doc: "The name."
    prop :loud, :boolean, default: false, doc: "When true, the greeting is loud."

    template ~PYRO"""
    <div>
      <pre :no-format :part="code">  def  hello(name),
        do: "Hello, <b :part="name">{name}</b>!"  &amp;<br/>  <i :if={loud}>LOUD</i><i :else>quiet</i>
    </pre>
      <p :part="plain">a   b
        c</p>
    </div>
    """

    stories do
      story :default do
        props name: "Ada"
        text :name, "Ada"
        text :code, ~s|def hello(name), do: "Hello, Ada!" & quiet|
        text :plain, "a b c"
      end

      story :loud do
        props name: "Ada", loud: true
        text :code, ~s|def hello(name), do: "Hello, Ada!" & LOUD|
      end
    end
  end
end
