defmodule Pyro.Studio.DirectivesTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Directives
  alias Pyro.Studio.MCP.Tools

  test "lists Pyro's directives first, with their docs" do
    [first | _] = all = Directives.all()
    assert first.source == "Pyro"
    names = Enum.map(all, & &1.name)
    assert ":if" in names and ":for" in names and ":on-<event>" in names
    assert Enum.all?(all, &(&1.kind in [:directive, :handler, :function]))
    assert Enum.all?(all, &is_binary(&1.doc))
  end

  test "lists the directives of an extension with its prefix" do
    assert Pyro.Keys.Extension in Directives.extensions()
    names = Enum.map(Directives.all([Pyro.Keys.Extension]), & &1.name)
    assert ":keys" in names
  end

  test "annotates the directives of highlighted HTML with their doc" do
    html =
      ~s(<span class="l-keyword-directive">:if</span> <span class="l-keyword-directive">:on-click</span> <span class="l-keyword-directive">:nope</span>)

    out = Directives.annotate(html)
    assert out =~ ~r/<span class="l-keyword-directive" title="[^"]+">:if<\/span>/
    assert out =~ ~r/<span class="l-keyword-directive" title="[^"]+">:on-click<\/span>/
    assert out =~ ~s(<span class="l-keyword-directive">:nope</span>)
  end

  test "escapes the hover text" do
    hovers = %{":if" => ~s(a "b" <c> & d)}
    out = Directives.annotate(~s(<span class="l-keyword-directive">:if</span>), hovers)
    assert out =~ ~s(title="a &quot;b&quot; &lt;c&gt; &amp; d")
  end

  test "the expressions' operators, forms and built-in functions have docs, not in the directives" do
    names = Enum.map(Directives.expressions(), & &1.name)
    assert "and" in names and "<>" in names and "Enum.map" in names and "date_add(...)" in names
    assert Enum.all?(Directives.expressions(), &is_binary(&1.doc))
    refute "and" in Enum.map(Directives.all(), & &1.name)
  end

  test "a template's operators and calls carry their doc, not the CSS's or the Elixir's around it" do
    source = ~S'''
    defmodule X do
      def a(l), do: l |> Enum.map(& &1)

      template ~PYRO"""
      <p :if={a > b and not c}>{Enum.map(l, & &1.id) |> join(", ")}{date_add(d, 1)}</p>
      """

      style ~CSS"""
      :host > [part~="a"] + b { width: 1px; }
      """
    end
    '''

    html = Pyro.Studio.Highlight.Pyro.html(source, language: "elixir")
    titled = fn text -> Regex.scan(~r/title="[^"]*">#{Regex.escape(text)}<\/span>/, html) end

    assert length(titled.("&gt;")) == 1
    assert length(titled.("and")) == 1
    assert length(titled.("not")) == 1
    assert length(titled.("date_add")) == 1
    # `Enum.map` in the template, by its whole name; not the module body's.
    assert length(titled.("map")) == 1
    assert html =~ ~r/title="Each item of a list[^"]*">map<\/span>/
    refute html =~ "data-expr"
  end

  test "the list_directives tool filters by prefix" do
    {:ok, [{:json, %{directives: entries}}]} = Tools.list_directives(%{prefix: ":f"})
    assert entries != []
    assert Enum.all?(entries, &String.starts_with?(&1.name, ":f"))
    assert Enum.all?(entries, &is_binary(&1.kind))
  end
end
