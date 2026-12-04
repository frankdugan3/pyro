defmodule Pyro.CSS.SigilTest do
  use ExUnit.Case, async: true

  import Pyro.CSS.Sigil

  alias Pyro.CSS.CST
  alias Pyro.CSS.CST.{Block, Declaration, QualifiedRule, Stylesheet, Value}

  defp compile(code) do
    Code.compile_string(code, "sigil_test_fixture.ex")
  end

  defp significant(children), do: Enum.reject(children, &CST.trivia?/1)

  test "returns the CST at compile time" do
    assert %Stylesheet{source: ":host { color: red; }"} = ~CSS":host { color: red; }"
  end

  test "returns a value node for content without a rule block" do
    assert %Value{children: [%CST.Function{name: "--space"}]} = ~CSS"--space(3)"
  end

  test "a heredoc records positions in the Elixir file" do
    line = __ENV__.line + 3

    sheet = ~CSS"""
    :host {
      color: red;
    }
    """

    [%QualifiedRule{line: rule_line, column: 5, block: %Block{children: children}}] =
      significant(sheet.children)

    assert rule_line == line
    assert [%Declaration{line: decl_line, column: 7}] = significant(children)
    assert decl_line == line + 1
  end

  test "a one-line sigil records columns after the delimiter" do
    [{mod, _}] =
      compile("""
      defmodule Pyro.CSS.SigilTest.OneLine do
        import Pyro.CSS.Sigil
        def css, do: ~CSS"a { b: c }"
      end
      """)

    %Stylesheet{children: [%QualifiedRule{line: 3, column: 21}]} = mod.css()
  end

  test "a syntax error in a heredoc is a compile error with the CSS position" do
    code = """
    defmodule Pyro.CSS.SigilTest.Broken do
      import Pyro.CSS.Sigil

      def css do
        ~CSS\"\"\"
          :host {
            color red;
          }
        \"\"\"
      end
    end
    """

    error = assert_raise CompileError, fn -> compile(code) end
    assert error.file =~ "sigil_test_fixture.ex"
    assert error.line == 7
    assert error.description =~ "line 7, column 9"
    assert error.description =~ "The declaration `color` has no `:` after its name."
  end

  test "an unclosed block reports the position of the opening brace" do
    code = """
    defmodule Pyro.CSS.SigilTest.Unclosed do
      import Pyro.CSS.Sigil

      def css do
        ~CSS\"\"\"
          :host {
            color: red;

            &:hover {
              color: blue;
          }
        \"\"\"
      end
    end
    """

    error = assert_raise CompileError, fn -> compile(code) end
    assert error.line == 6
    assert error.description =~ "line 6, column 13"
  end

  test "modifiers are not allowed" do
    code = """
    defmodule Pyro.CSS.SigilTest.Modifier do
      import Pyro.CSS.Sigil
      def css, do: ~CSS"a {}"x
    end
    """

    error = assert_raise CompileError, fn -> compile(code) end
    assert error.description =~ "modifiers"
  end

  test "interpolation is not allowed" do
    interpolation =
      {:"::", [], [{{:., [], [Kernel, :to_string]}, [], [{:x, [], nil}]}, {:binary, [], nil}]}

    ast = {:sigil_CSS, [line: 1], [{:<<>>, [line: 1], ["a", interpolation]}, []]}

    assert_raise CompileError, ~r/interpolation/, fn ->
      Macro.expand(ast, __ENV__)
    end
  end
end
