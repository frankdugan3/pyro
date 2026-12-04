defmodule Pyro.CSS.TokenizerTest do
  use ExUnit.Case, async: true

  alias Pyro.CSS.{Token, Tokenizer}

  defp tokens(source), do: Enum.reject(Tokenizer.tokenize(source), &(&1.type == :whitespace))
  defp token(source), do: hd(Tokenizer.tokenize(source))

  test "raw fields join back to the source" do
    source = "a{b:c}/* x */ url(x) \"s\\\"\" 1.5e3px #id -->é\r\n\f;"
    assert source |> Tokenizer.tokenize() |> Enum.map_join(& &1.raw) == source
  end

  describe "numbers" do
    test "decimal, exponent and sign forms" do
      assert %Token{type: :number, value: 500.0, flag: :number, raw: ".5e3"} = token(".5e3")
      assert %Token{type: :number, value: 0.5, raw: "+.5"} = token("+.5")
      assert %Token{type: :number, value: -0.01} = token("-1E-2")
      assert %Token{type: :number, value: 42, flag: :integer} = token("42")
      assert %Token{type: :number, value: 1.0e10} = token("1e+10")
    end

    test "dimensions keep the unit and the raw text" do
      assert %Token{type: :dimension, value: 0.5, unit: "rem", raw: "0.50rem"} = token("0.50rem")
      assert %Token{type: :dimension, value: 2, unit: "n"} = token("2n")
      assert %Token{type: :dimension, value: 1, unit: "e"} = token("1e")
      assert %Token{type: :dimension, unit: "--x"} = token("1--x")
    end

    test "percentages" do
      assert %Token{type: :percentage, value: 75, raw: "75%"} = token("75%")
    end

    test "a dot that does not start a number is a delimiter" do
      assert [%Token{type: :delim, value: "."}, %Token{type: :ident, value: "a"}] = tokens(".a")
    end
  end

  describe "identifiers and functions" do
    test "custom property names are idents" do
      assert %Token{type: :ident, value: "--_bg"} = token("--_bg")
      assert %Token{type: :ident, value: "--"} = token("--")
      assert %Token{type: :ident, value: "-webkit-box"} = token("-webkit-box")
    end

    test "dashed functions" do
      assert [%Token{type: :function, value: "--color", raw: "--color("} | _] =
               tokens("--color(primary)")
    end

    test "escapes" do
      assert %Token{type: :ident, value: "1x", raw: "\\31 x"} = token("\\31 x")
      assert %Token{type: :ident, value: "a:b"} = token("a\\:b")
      assert %Token{type: :ident, value: <<0xFFFD::utf8>>} = token("\\0")
      assert %Token{type: :ident, value: "é"} = token("\\e9")
    end

    test "unicode" do
      assert %Token{type: :ident, value: "日本"} = token("日本")
      assert [%Token{type: :ident}, %Token{type: :ident, value: "ü", column: 3}] = tokens("a ü")
    end

    test "at-keywords and hashes" do
      assert %Token{type: :at_keyword, value: "media", raw: "@media"} = token("@media")
      assert %Token{type: :at_keyword, value: "-x"} = token("@-x")
      assert %Token{type: :delim, value: "@"} = token("@1")
      assert %Token{type: :hash, value: "main", flag: :id} = token("#main")
      assert %Token{type: :hash, value: "1a", flag: :unrestricted} = token("#1a")
      assert %Token{type: :delim, value: "#"} = token("# ")
    end

    test "CDO and CDC" do
      assert [%Token{type: :cdo}, %Token{type: :cdc}] = tokens("<!-- -->")
    end
  end

  describe "strings and URLs" do
    test "strings resolve escapes" do
      assert %Token{type: :string, value: "a\"b", raw: ~S("a\"b")} = token(~S("a\"b"))
      assert %Token{type: :string, value: "ab"} = token("'a\\\nb'")
    end

    test "unclosed and bad strings" do
      assert %Token{type: :string, flag: :unclosed} = token("\"abc")
      assert %Token{type: :bad_string} = token("\"abc\ndef\"")
    end

    test "unquoted URLs" do
      assert %Token{type: :url, value: "a.png", raw: "url( a.png )"} = token("url( a.png )")
      assert %Token{type: :url, value: "x"} = token("URL(x)")
      assert %Token{type: :url, flag: :unclosed} = token("url(x")
      assert %Token{type: :bad_url} = token("url(a b)")
    end

    test "quoted URLs are functions" do
      assert [
               %Token{type: :function, value: "url"},
               %Token{type: :string, value: "x"},
               %Token{type: :")"}
             ] =
               tokens("url( \"x\")")
    end
  end

  describe "comments" do
    test "comments are tokens" do
      assert [%Token{type: :comment, value: " x ", raw: "/* x */"}] =
               Tokenizer.tokenize("/* x */")

      assert [%Token{type: :comment, flag: :unclosed}] = Tokenizer.tokenize("/* x")
    end
  end

  describe "positions" do
    test "lines and columns start at 1" do
      [a, _ws, b] = Tokenizer.tokenize("a\n  b")
      assert {a.line, a.column, a.offset} == {1, 1, 0}
      assert {b.line, b.column, b.offset} == {2, 3, 4}
    end

    test "CRLF is one line break" do
      [_a, _ws, b] = Tokenizer.tokenize("a\r\nb")
      assert {b.line, b.column} == {2, 1}
    end

    test "options offset the positions" do
      [a, _ws, b] = Tokenizer.tokenize("a\nb", line: 10, column: 7, indentation: 4)
      assert {a.line, a.column} == {10, 7}
      assert {b.line, b.column} == {11, 5}
    end
  end
end
