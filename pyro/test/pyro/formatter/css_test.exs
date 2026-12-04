defmodule Pyro.Formatter.CSSTest do
  use ExUnit.Case, async: true

  alias Pyro.CSS
  alias Pyro.CSS.CST
  alias Pyro.CSS.CST.{AtRule, Block, Declaration, QualifiedRule, Stylesheet, Value}
  alias Pyro.Formatter.CSS, as: Formatter

  defp format(source, opts \\ []), do: Formatter.format(source, opts)

  # A form of the CST without positions, trivia or declaration order. The
  # formatter must keep this form the same.
  defp canonical(source) do
    case CSS.parse_stylesheet_or_value(source) do
      {:ok, %Stylesheet{} = sheet} -> {:sheet, canonical_nodes(CST.strip_trivia(sheet).children)}
      {:ok, %Value{children: children}} -> {:value, CST.value_to_string(children)}
    end
  end

  defp canonical_nodes(nodes) do
    {decls, others} = Enum.split_with(nodes, &match?(%Declaration{}, &1))
    {decls |> Enum.map(&canonical_node/1) |> Enum.sort(), Enum.map(others, &canonical_node/1)}
  end

  defp canonical_node(%Declaration{} = d),
    do: {:decl, d.name, CST.value_to_string(d.value), d.important?}

  defp canonical_node(%QualifiedRule{prelude: p, block: b}),
    do: {:rule, CST.selector_to_string(p), canonical_block(b)}

  defp canonical_node(%AtRule{} = r),
    do: {:at, r.name, CST.value_to_string(r.prelude), r.block && canonical_block(r.block)}

  defp canonical_block(%Block{children: c}), do: canonical_nodes(c)

  describe "corpus" do
    for {source, i} <- Enum.with_index(Pyro.CSSCorpus.sources()) do
      test "entry #{i} is idempotent and keeps its meaning" do
        source = unquote(source)
        once = format(source)
        assert format(once) == once
        assert canonical(once) == canonical(source)

        unsorted = format(source, sort_properties: false)
        assert format(unsorted, sort_properties: false) == unsorted
        assert canonical(unsorted) == canonical(source)
      end
    end
  end

  test "formats the Button example" do
    assert format(Pyro.CSSCorpus.button()) == """
           :host {
             --_bg: --color(neutral, surface);
             --_fg: --color(neutral, contrast);
             --_border: --color(neutral, accent);
             --_hover-bg: --color(neutral, hover);
             --_control-block-size: --default(control-block-size, --size(control));
           }

           [part~="base"] {
             min-block-size: var(--_control-block-size);
             padding-inline: --fluid(0.5rem, 0.75rem);
             border: solid --border-width(control) var(--_border);
             border-radius: --radius(control);
             background: var(--_bg);
             color: var(--_fg);

             &:hover {
               background: var(--_hover-bg);
             }
           }

           :host([intent="confirm"]) {
             --_bg: --color(primary, contrast);
             --_fg: --color(primary, surface);
             --_hover-bg: --mix(--color(primary, contrast), --color(primary, surface), 15%);
           }

           :host(:state(disabled)) {
             color: --color(neutral, contrast, 40%);
           }
           """
  end

  test "normalizes spacing around colons, commas and combinators" do
    assert format(":host>a,b   ~ c{color:red;margin:0 ,1px}\n") ==
             ":host > a, b ~ c {\n  margin: 0, 1px;\n  color: red;\n}\n"
  end

  test "keeps comments with the next node" do
    source = "/* host */\n:host {\n  color: red; /* why */ display: flex;\n  /* end */\n}\n"

    assert format(source) ==
             "/* host */\n:host {\n  /* why */\n  display: flex;\n  color: red;\n  /* end */\n}\n"
  end

  test "keeps nested rules and at-rules after declarations in source order" do
    source = """
    a {
      color: red;
      @media (width >= 80rem) { color: blue }
      &:hover { color: green }
    }
    """

    assert format(source) == """
           a {
             color: red;

             @media (width >= 80rem) {
               color: blue;
             }

             &:hover {
               color: green;
             }
           }
           """
  end

  test "does not move declarations across a nested rule" do
    assert format(
             "a {\n  color: red;\n  & b { x: y; }\n  display: flex;\n  position: relative;\n}"
           ) ==
             "a {\n  color: red;\n\n  & b {\n    x: y;\n  }\n\n  position: relative;\n  display: flex;\n}"
  end

  describe "sort_properties" do
    defp sorted(decls), do: "a {\n" <> Enum.map_join(decls, &"  #{&1};\n") <> "}\n"

    test "orders groups and keeps custom properties first in source order" do
      assert format(
               sorted(["color: red", "--_b: 1", "display: grid", "--_a: 2", "position: absolute"])
             ) ==
               sorted(["--_b: 1", "--_a: 2", "position: absolute", "display: grid", "color: red"])
    end

    test "keeps a longhand before its shorthand when the source has it so" do
      decls = ["border-color: red", "padding-inline: 1px", "border: 1px solid", "padding: 0"]

      assert format(sorted(decls)) ==
               sorted([
                 "padding-inline: 1px",
                 "padding: 0",
                 "border-color: red",
                 "border: 1px solid"
               ])
    end

    test "keeps the source order in a property family" do
      assert format(
               sorted([
                 "border-color: red",
                 "border-width: 1px",
                 "margin-inline: 0",
                 "margin: 1px"
               ])
             ) ==
               sorted([
                 "margin-inline: 0",
                 "margin: 1px",
                 "border-color: red",
                 "border-width: 1px"
               ])

      assert format(
               sorted([
                 "line-height: 1",
                 "color: red",
                 "font: 1rem x",
                 "margin-top: 0",
                 "margin-block: 1px"
               ])
             ) ==
               sorted([
                 "margin-top: 0",
                 "margin-block: 1px",
                 "color: red",
                 "line-height: 1",
                 "font: 1rem x"
               ])
    end

    test "keeps a shorthand before its longhands" do
      assert format(sorted(["color: red", "padding: 0", "opacity: 1", "padding-inline: 1px"])) ==
               sorted(["padding: 0", "padding-inline: 1px", "color: red", "opacity: 1"])
    end

    test "keeps duplicate properties in order" do
      assert format(sorted(["color: red", "display: grid", "color: blue"])) ==
               sorted(["display: grid", "color: red", "color: blue"])
    end

    test "sorts unknown properties last in source order" do
      assert format(sorted(["zoom: 1", "color: red", "-webkit-foo: 1"])) ==
               sorted(["color: red", "zoom: 1", "-webkit-foo: 1"])
    end

    test "can be turned off" do
      source = sorted(["color: red", "display: grid"])
      assert format(source, sort_properties: false) == source
    end

    test "does not move declarations across `all`" do
      assert format(sorted(["color: red", "all: unset", "display: grid", "opacity: 1"])) ==
               sorted(["color: red", "all: unset", "display: grid", "opacity: 1"])
    end
  end

  describe "sigil content" do
    test "keeps one-line content on one line" do
      assert format(":host{color:red;&:hover{color:blue}}") ==
               ":host { color: red; &:hover { color: blue; } }"

      assert format("--color( primary ,surface )") == "--color(primary, surface)"
    end

    test "returns content that does not parse unchanged" do
      for source <- [":host { color: red", "a { color red; }", "}", "a { b: \"x\n}"] do
        assert format(source) == source
      end
    end

    test "indents relative to column 0 and keeps the final newline" do
      assert format("  :host {\n      color: red;\n  }\n") == ":host {\n  color: red;\n}\n"
      assert format(":host {\n  color: red;\n}") == ":host {\n  color: red;\n}"
    end

    test "accepts the migrate option" do
      source = ":host {\n  color: red;\n}\n"
      assert format(source, migrate: true) == source
    end
  end

  describe "Pyro.Formatter" do
    test "collects features from the kinds" do
      assert Pyro.Formatter.features([]) == [sigils: [:CSS, :PYRO], extensions: [".ex", ".exs"]]

      assert Pyro.Formatter.kinds() == [
               Pyro.Formatter.CSS,
               Pyro.Formatter.Template,
               Pyro.Formatter.Dsl
             ]
    end

    test "dispatches by sigil" do
      assert Pyro.Formatter.format("a{b:c}\n", sigil: :CSS) == "a {\n  b: c;\n}\n"
      assert Pyro.Formatter.format("a{b:c}\n", sigil: :H) == "a{b:c}\n"
      assert Pyro.Formatter.format("a{b:c}\n", extension: ".md") == "a{b:c}\n"
    end

    test "formats a sigil through Code.format_string!/2" do
      code = """
      defmodule Button do
        def css do
          ~CSS\"\"\"
            :host{color:red;display:block}
          \"\"\"
        end
      end
      """

      sigils = [CSS: &Pyro.Formatter.format(&1, &2)]

      assert IO.iodata_to_binary(Code.format_string!(code, sigils: sigils)) <> "\n" == """
             defmodule Button do
               def css do
                 ~CSS\"\"\"
                 :host {
                   display: block;
                   color: red;
                 }
                 \"\"\"
               end
             end
             """
    end
  end
end
