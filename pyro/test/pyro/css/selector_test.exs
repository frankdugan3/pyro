defmodule Pyro.CSS.SelectorTest do
  use ExUnit.Case, async: true

  alias Pyro.CSS
  alias Pyro.CSS.{ParseError, Selector, Token}
  alias Pyro.CSS.Selector.{Complex, Compound}

  defp parse!(source), do: Selector.parse!(source)

  defp simples(source) do
    [%Complex{parts: [%Compound{selectors: selectors}]}] = parse!(source)
    selectors
  end

  test ":host([intent=\"confirm\"])" do
    assert [{:pseudo_class, "host", [%Complex{parts: [%Compound{selectors: [attr], column: 7}]}]}] =
             simples(~S|:host([intent="confirm"])|)

    assert attr == {:attribute, "intent", "=", "confirm", nil}
  end

  test ":host(:state(loading))" do
    assert [{:pseudo_class, "host", [%Complex{parts: [%Compound{selectors: [state]}]}]}] =
             simples(":host(:state(loading))")

    assert {:pseudo_class, "state", [%Token{type: :ident, value: "loading"}]} = state
  end

  test "[part~=\"base\"]" do
    assert simples(~S|[part~="base"]|) == [{:attribute, "part", "~=", "base", nil}]
    assert simples("[part~=base i]") == [{:attribute, "part", "~=", "base", "i"}]
    assert simples("[disabled]") == [{:attribute, "disabled", nil, nil, nil}]
  end

  test "&:hover and &::before" do
    assert simples("&:hover") == [{:nesting}, {:pseudo_class, "hover", nil}]
    assert simples("&::before") == [{:nesting}, {:pseudo_element, "before", nil}]
  end

  test "::slotted(p)" do
    assert [
             {:pseudo_element, "slotted",
              [%Complex{parts: [%Compound{selectors: [{:type, "p"}]}]}]}
           ] =
             simples("::slotted(p)")
  end

  test ~S|:host([intent="x"]) [part~="base"]| do
    assert [
             %Complex{
               parts: [%Compound{column: 1} = host, :descendant, %Compound{column: 21} = part]
             }
           ] =
             parse!(~S|:host([intent="x"]) [part~="base"]|)

    assert [{:pseudo_class, "host", [_]}] = host.selectors
    assert part.selectors == [{:attribute, "part", "~=", "base", nil}]
  end

  test "combinators and lists" do
    assert [
             %Complex{
               parts: [
                 %Compound{},
                 :child,
                 %Compound{},
                 :next_sibling,
                 %Compound{},
                 :subsequent_sibling,
                 %Compound{}
               ]
             },
             %Complex{parts: [:child, %Compound{}]}
           ] = parse!("a>b + c ~ d, > e")
  end

  test "simple selector kinds" do
    assert simples("div.a#b*") == [{:type, "div"}, {:class, "a"}, {:id, "b"}, {:universal}]
    assert [{:pseudo_class, "nth-child", args}] = simples(":nth-child(2n + 1)")
    assert CSS.CST.value_to_string(args) == "2n + 1"
    assert [{:pseudo_class, "not", [_, _]}] = simples(":not(.a, .b)")
    assert [{:pseudo_class, "has", [%Complex{parts: [:child, _]}]}] = simples(":has(> img)")
  end

  test "parses a prelude from the CST with positions" do
    sheet = CSS.parse!("a {}\n  :host b {}")
    [_, _, %{prelude: prelude}] = sheet.children

    assert [
             %Complex{
               line: 2,
               column: 3,
               parts: [%Compound{line: 2, column: 3}, :descendant, %Compound{line: 2, column: 9}]
             }
           ] =
             parse!(prelude)
  end

  test "errors" do
    assert {:error, %ParseError{message: "A selector cannot contain `%`.", column: 3}} =
             Selector.parse("a %")

    assert {:error, %ParseError{message: "A selector is missing here."}} = Selector.parse("a, ")
    assert {:error, %ParseError{}} = Selector.parse("a > > b")
    assert {:error, %ParseError{}} = Selector.parse("a >")
    assert {:ok, _} = Selector.parse(".a div.b")
    assert {:error, %ParseError{}} = Selector.parse("[=x]")
    assert {:error, %ParseError{}} = Selector.parse(".a:")

    assert {:error,
            %ParseError{message: "A type selector must come first in a compound selector."}} =
             Selector.parse(".a/**/div")
  end

  test "to_string/1 prints normal CSS" do
    for {source, expected} <- [
          {~S|:host([intent="confirm"])|, ~S|:host([intent="confirm"])|},
          {"[part~=base]", ~S|[part~="base"]|},
          {"a>b,c   d", "a > b, c d"},
          {"&::slotted( p )", "&::slotted(p)"},
          {":host(:state(loading))", ":host(:state(loading))"},
          {".a\\:b", ".a\\:b"},
          {"[a=\"x\\\"y\" s]", ~S|[a="x\"y" s]|}
        ] do
      assert source |> parse!() |> Selector.to_string() == expected
    end
  end
end
