defmodule Pyro.Dsl.CssErrorsTest do
  # One test for each DSL error of a component's `style`
  # (`Pyro.Component.Style`): selectors, at-rules, declarations, design
  # functions, custom properties, concepts and propagation.
  use ExUnit.Case, async: true

  alias Pyro.Dsl.Error

  @design Path.expand("../../support/design.json", __DIR__)

  # A test's `@tag dsl_error:` is the code that every error it gets has.
  setup {Pyro.Test.DslError, :expect_tagged_code}

  # Compiles a component whose `component` section is `body`, and returns
  # the DSL error. The body starts on line 8 of the compiled file.
  defp error(body) do
    name = "Pyro.Dsl.CssErrorsTest.C#{System.unique_integer([:positive])}"

    source = """
    defmodule #{name} do
      use Pyro.Component, design: #{inspect(@design)}

      component :c do

        description "C."
        guide "C."
    #{body}
      end
    end
    """

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      send(self(), {:result, try_compile(source)})
    end)

    receive do
      {:result, result} -> result
    end
  end

  defp try_compile(source) do
    Code.compile_string(source, "css_errors_test.ex")
    flunk("expected a DSL error")
  rescue
    e in Spark.Error.DslError -> Pyro.Test.DslError.assert_tagged_code(e)
  end

  defp at(error), do: {Error.anno_line(error.location), Error.anno_column(error.location)}

  # A template with the part `label`, and `style` with `css` as its content.
  defp styled(css, extra \\ "") do
    """
    #{extra}
        template ~PYRO"<div><span :part=\\"label\\">x</span></div>"

        style ~CSS\"\"\"
    #{css}
        \"\"\"
    """
  end

  describe "syntax" do
    @tag dsl_error: :css_syntax
    test "`style` is a `~CSS` stylesheet" do
      e =
        error(~S'''
            template ~PYRO"<div>x</div>"
            style "color: red"
        ''')

      assert e.message =~ ~s(`style` must be a `~CSS` stylesheet, but it is "color: red".)
    end

    @tag dsl_error: :css_syntax
    test "a selector parses" do
      e = error(styled("    [part~=] {\n      color: red;\n    }"))
      assert e.message =~ "This attribute selector has no valid value."
      assert e.path == [:component, :style]
      # The rule is on line 12, inside the `~CSS` heredoc.
      assert at(e) == {12, 5}
    end
  end

  describe "selectors" do
    @tag dsl_error: :css_unknown_part
    test "name a part of the template" do
      e = error(styled(~S'    [part~="labl"] {' <> "\n      color: red;\n    }"))

      assert e.message =~
               "the selector uses the part `labl`, which the template does not declare."

      assert e.message =~ "Did you mean"
      assert {_, _} = at(e)
    end

    @tag dsl_error: :css_unknown_state
    test "name a state of the component" do
      e = error(styled("    :host(:state(open)) {\n      color: red;\n    }"))

      assert e.message =~
               "the selector uses the state `open`, which the component does not declare."
    end

    @tag dsl_error: :css_unknown_variant
    test "name a value of a reflected enum prop" do
      e =
        error(
          styled(
            ~S'    :host([data-size="xl"]) {' <> "\n      color: red;\n    }",
            ~S'    prop :size, {:enum, [:sm, :md]}, default: :sm, reflect?: true, doc: "A size."'
          )
        )

      assert e.message =~ ~s(the selector uses data-size="xl", but prop :size has no such value.)
    end

    @tag dsl_error: :css_unreflected_prop
    test "name a prop that reflects" do
      e =
        error(
          styled(
            ~S'    :host([data-size="sm"]) {' <> "\n      color: red;\n    }",
            ~S'    prop :size, {:enum, [:sm, :md]}, default: :sm, doc: "A size."'
          )
        )

      assert e.message =~
               "the selector uses the attribute `data-size`, but prop :size does not reflect."

      assert e.message =~ "add `reflect?: true` to prop :size."
    end

    @tag dsl_error: :css_unknown_slot
    test "do not style slot content with `::slotted`" do
      e = error(styled("    ::slotted(span) {\n      color: red;\n    }"))
      assert e.message =~ "`::slotted` styles slot content through a shadow root"
    end

    @tag dsl_error: :css_forbidden_selector
    test "do not select by class, type or ID" do
      e = error(styled("    .label {\n      color: red;\n    }"))
      assert e.message =~ "the selector `.label` is outside the expected structure."

      e = error(styled("    span {\n      color: red;\n    }"))
      assert e.message =~ "the selector `span` is outside the expected structure."
    end

    # Tags only inside a part with `rich_text()`, and only those of rich text.
    @tag dsl_error: :css_forbidden_selector
    test "select by tag only inside rich text" do
      e = error(styled(~S'    [part~="label"] a {' <> "\n      color: red;\n    }"))
      assert e.message =~ ~s(the selector `[part~="label"] a` is outside the expected structure.)

      rich = """
          template ~PYRO"<div><div :part=\\"note\\" :concept={rich_text()}></div></div>"

          style ~CSS\"\"\"
          [part~="note"] div {
            color: red;
          }
          \"\"\"
      """

      e = error(rich)
      assert e.message =~ "reaches into rich text with more than tags"
    end
  end

  describe "at-rules" do
    @tag dsl_error: :css_forbidden_at_rule
    test "use only the conditions inside rules" do
      e = error(styled("    @font-face {\n      font-family: x;\n    }"))

      assert e.message =~
               "`style` uses `@font-face`, which the emitters own or Pyro does not allow."
    end

    @tag dsl_error: :css_forbidden_at_rule
    test "a `@keyframes` starts with the name of the component" do
      e =
        error(styled("    @keyframes spin {\n      from {\n        opacity: 0;\n      }\n    }"))

      assert e.message =~ "`@keyframes spin` does not start with the name of the component."
      assert e.message =~ "name it `c-spin`"
    end
  end

  describe "declarations" do
    @tag dsl_error: :css_important
    test "do not use `!important`" do
      e = error(styled("    :host {\n      color: red !important;\n    }"))
      assert e.message =~ "the declaration `color` uses `!important`."
    end

    @tag dsl_error: :css_public_write
    test "do not write a public custom property" do
      e = error(styled("    :host {\n      --gap: 1px;\n    }"))
      assert e.message =~ "the declaration writes the public custom property `--gap`."
      assert e.message =~ "`--_gap`"
    end

    @tag dsl_error: :css_unknown_property
    test "set properties that Pyro knows" do
      e = error(styled("    :host {\n      colr: red;\n    }"))
      assert e.message =~ "the property `colr` is not in the Pyro property list."
    end

    @tag dsl_error: :css_undeclared_private
    test "read private properties that the component declares" do
      e = error(styled("    :host {\n      color: var(--_tone);\n    }"))

      assert e.message =~
               "`var(--_tone)` reads a private property that the component does not declare."
    end
  end

  describe "design functions" do
    @tag dsl_error: :css_unknown_function
    test "a dashed function is a design accessor or function" do
      e = error(styled("    :host {\n      color: --colour(neutral, contrast);\n    }"))
      assert e.message =~ "`--colour()` is not a design accessor or a design function."
      assert e.message =~ "Did you mean"

      e = error(styled("    :host {\n      color: var(--tone);\n    }"))
      assert e.message =~ "`var()` reads a property that is not a private `--_` property."
    end

    @tag dsl_error: :css_function_arguments
    test "a design function gets its arguments" do
      e = error(styled("    :host {\n      color: --color(neutral);\n    }"))
      assert e.message =~ "`--color()` takes a role, a step and an optional alpha percentage."

      e = error(styled("    :host {\n      color: --mix(red, blue);\n    }"))
      assert e.message =~ "`--mix()` takes two colors and a percentage."
    end
  end

  describe "custom properties" do
    @custom_property ~S'''
        custom_property :gap, :length, description: "The gap.", guide: "Set it for more room."
    '''

    @tag dsl_error: :css_unknown_custom_property
    test "`--default()` names a declared custom property" do
      e =
        error(
          styled(
            "    :host {\n      --_gap: --default(gap, 1px);\n      gap: --default(gapp, 1px);\n    }",
            @custom_property
          )
        )

      assert e.message =~
               "`--default(gapp)` names a custom property that the component does not declare."
    end

    @tag dsl_error: :css_unused_custom_property
    test "a declared custom property is read" do
      e = error(styled("    :host {\n      gap: 1px;\n    }", @custom_property))

      assert e.message =~ "custom property :gap is never read with `--default()`."
    end

    @tag dsl_error: :css_custom_property_value
    test "a custom property has a fallback or a value in every theme" do
      e = error(styled("    :host {\n      gap: --default(gap);\n    }", @custom_property))

      assert e.message =~
               "custom property :gap has a `--default()` call with no fallback, and not every theme sets it."
    end
  end

  describe "concepts and propagation" do
    @tag dsl_error: :css_concept_property
    test "a style does not set what a concept on the part owns" do
      e =
        error(~S'''
            template ~PYRO"<div><button type=\"button\" :part=\"close\" :concept={control(:ghost)}>x</button></div>"

            style ~CSS"""
            [part~="close"] {
              border-radius: 0;
            }
            """
        ''')

      assert e.message =~ "`style` sets `border-radius` on part :close, but concept :control owns"
    end

    @tag dsl_error: :css_propagation
    test "an inherited property on a part with a slot propagates" do
      e =
        error(~S'''
            slot :inner_block, doc: "The text."
            template ~PYRO"<div><span :part=\"label\"><:slot /></span></div>"

            style ~CSS"""
            [part~="label"] {
              color: red;
            }
            """
        ''')

      assert e.message =~
               "`style` sets the inherited property `color` on part :label, which contains a slot."

      assert e.message =~ "add `propagate: [:color]`"
    end
  end
end
