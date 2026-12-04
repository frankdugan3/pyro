defmodule Pyro.CSS.ParseTest do
  use ExUnit.Case, async: true

  alias Pyro.CSS
  alias Pyro.CSS.{CST, ParseError, Token}

  alias Pyro.CSS.CST.{
    AtRule,
    Block,
    Comment,
    Declaration,
    Function,
    QualifiedRule,
    SimpleBlock,
    Stylesheet
  }

  defp significant(children), do: Enum.reject(children, &CST.trivia?/1)

  describe "lossless round trip" do
    for {source, i} <- Enum.with_index(Pyro.CSSCorpus.sources()) do
      test "corpus entry #{i}" do
        source = unquote(source)
        assert CST.to_string(CSS.parse!(source)) == source
      end
    end

    test "the stylesheet records its source" do
      assert %Stylesheet{source: "a{}"} = CSS.parse!("a{}")
    end
  end

  describe "structure" do
    test "rules, declarations and nested rules keep source order" do
      sheet = CSS.parse!(":host { color: red; &:hover { color: blue } padding: 0 }")
      [%QualifiedRule{block: %Block{children: children}}] = significant(sheet.children)

      assert [
               %Declaration{name: "color"},
               %QualifiedRule{},
               %Declaration{name: "padding", semicolon?: false}
             ] = significant(children)
    end

    test "a:hover in a block is a nested rule, not a declaration" do
      sheet = CSS.parse!("@media x { a:hover { color: red } }")
      [%AtRule{name: "media", block: %Block{children: children}}] = significant(sheet.children)
      assert [%QualifiedRule{prelude: prelude}] = significant(children)
      assert CST.value_to_string(prelude) == "a:hover"
    end

    test "important declarations" do
      sheet = CSS.parse!("a { color: red ! important }")
      [%QualifiedRule{block: block}] = significant(sheet.children)
      [%Declaration{important?: true} = decl] = significant(block.children)
      assert CST.value_to_string(decl.value) == "red"
    end

    test "at-rules without a block" do
      sheet = CSS.parse!("@layer a, b;")
      assert [%AtRule{name: "layer", block: nil, semicolon?: true}] = sheet.children
    end

    test "functions and simple blocks" do
      {:ok, [%Function{name: "--color", children: children}]} =
        CSS.parse_value("--color(primary, surface, 75%)")

      assert [
               %Token{value: "primary"},
               %Token{type: :comma},
               %Token{value: "surface"},
               %Token{type: :comma},
               %Token{type: :percentage, value: 75}
             ] = CST.strip_trivia(children)

      {:ok, [%SimpleBlock{kind: "("}]} = CSS.parse_value("(a)")
      {:ok, [%SimpleBlock{kind: "["}]} = CSS.parse_value("[a]")
    end

    test "comments are nodes" do
      assert [%Comment{text: " x ", line: 1, column: 1} | _] = CSS.parse!("/* x */ a {}").children
    end

    test "nodes carry positions" do
      sheet = CSS.parse!("a {\n  color: red;\n  @media x { b {} }\n}")

      [%QualifiedRule{line: 1, column: 1, block: %Block{line: 1, column: 3} = block}] =
        sheet.children

      [%Declaration{line: 2, column: 3}, %AtRule{line: 3, column: 3}] =
        significant(block.children)
    end

    test "positions honor the options" do
      sheet = CSS.parse!("a {\n  color: red;\n}", line: 10, column: 5, indentation: 4)
      [%QualifiedRule{line: 10, column: 5, block: block}] = sheet.children
      [%Declaration{line: 11, column: 7}] = significant(block.children)
    end
  end

  describe "errors" do
    defp error(source), do: assert({:error, %ParseError{}} = CSS.parse(source)) |> elem(1)

    test "an unclosed block" do
      assert %ParseError{message: "This block has no closing `}`.", line: 2, column: 3} =
               error("a {}\nb { c { color: red }")
    end

    test "an unclosed string" do
      assert %ParseError{line: 1, column: 14} = error("a { content: \"x }")
      assert %ParseError{line: 1, column: 14} = error("a { content: \"x\n}")
    end

    test "an unclosed function" do
      assert %ParseError{message: "The function `var(` has no closing `)`.", column: 12} =
               error("a { color: var(--x }")
    end

    test "an unclosed comment" do
      assert %ParseError{message: "This comment has no closing `*/`.", column: 3} =
               error("a /* x")
    end

    test "a declaration without a colon" do
      assert %ParseError{
               message: "The declaration `color` has no `:` after its name.",
               line: 2,
               column: 3
             } =
               error("a {\n  color red;\n}")

      assert %ParseError{line: 1, column: 5} = error("a { color red }")
    end

    test "a stray closing brace" do
      assert %ParseError{message: "This `}` has no matching `{`.", line: 1, column: 5} =
               error("a {}}")

      assert %ParseError{column: 1} = error("} a {}")
    end

    test "a rule without a block" do
      assert %ParseError{message: "This rule has no `{}` block.", column: 6} = error("a {} b")
    end

    test "parse!/2 raises with the position in the message" do
      assert_raise ParseError, "This `}` has no matching `{`. (line 1, column 1)", fn ->
        CSS.parse!("}")
      end
    end

    test "parse_value/2 reports errors" do
      assert {:error, %ParseError{message: "The function `--color(` has no closing `)`."}} =
               CSS.parse_value("--color(a, b")
    end
  end

  describe "strip_trivia/1" do
    test "removes comments and whitespace and keeps positions" do
      sheet =
        "a /* c */ b , c { color : /* x */ red  blue ; }" |> CSS.parse!() |> CST.strip_trivia()

      [%QualifiedRule{prelude: prelude, block: block}] = sheet.children
      assert CST.to_string(prelude) == "a b,c"
      [%Declaration{before_colon: [], value: value}] = block.children
      assert CST.to_string(value) == "red blue"
      assert [%Token{value: "red", column: 35} | _] = value
    end
  end

  describe "value_to_string/1" do
    test "normalizes whitespace and commas" do
      {:ok, values} = CSS.parse_value("  --mix( --color(a,b) ,  --color( c , d ),15% )  ")
      assert CST.value_to_string(values) == "--mix(--color(a, b), --color(c, d), 15%)"
    end

    test "keeps comments between tokens" do
      {:ok, values} = CSS.parse_value("a/**/b  c")
      assert CST.value_to_string(values) == "a/**/b c"
    end
  end
end
