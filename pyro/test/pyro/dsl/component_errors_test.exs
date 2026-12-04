defmodule Pyro.Dsl.ComponentErrorsTest do
  # One test for each DSL error of the `component` section outside the
  # template expressions and the `style`: props, slots, events, fragments,
  # helpers, controllers, families, messages, the root and the template
  # syntax.
  use ExUnit.Case, async: true

  alias Pyro.Component.Info
  alias Pyro.Dsl.Error

  @design Path.expand("../../support/design.json", __DIR__)

  # A test's `@tag dsl_error:` is the code that every error it gets has.
  setup {Pyro.Test.DslError, :expect_tagged_code}

  # Compiles a component whose `component` section starts with a name,
  # a description and a guide, then `body`, and returns the DSL error.
  defp error(body) do
    compile_error("""
    defmodule #{unique()} do
      use Pyro.Component, design: #{inspect(@design)}

      component :c do

        description "C."
        guide "C."
    #{body}
      end
    end
    """)
  end

  defp compile_error(source) do
    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      send(self(), {:result, try_compile(source)})
    end)

    receive do
      {:result, result} -> result
    end
  end

  defp try_compile(source) do
    Code.compile_string(source, "component_errors_test.ex")
    flunk("expected a DSL error")
  rescue
    e in Spark.Error.DslError -> Pyro.Test.DslError.assert_tagged_code(e)
  end

  defp unique, do: "Pyro.Dsl.ComponentErrorsTest.C#{System.unique_integer([:positive])}"

  defp at(error), do: {Error.anno_line(error.location), Error.anno_column(error.location)}

  @tag dsl_error: :missing_template
  test "a component has a template" do
    e = error(~S'    prop :label, :string, doc: "A label."')

    assert e.message =~ "component :c has no `template`."
    assert e.message =~ "add `template ~PYRO"
  end

  @tag dsl_error: :missing_documentation
  test "a component, a prop and a slot have documentation" do
    e =
      compile_error("""
      defmodule #{unique()} do
        use Pyro.Component, design: #{inspect(@design)}

        component :c do

          guide "C."
          template ~PYRO"<div>x</div>"
        end
      end
      """)

    assert e.message =~ "component :c has no `description`."

    e =
      error(~S'''
          prop :label, :string
          template ~PYRO"<div>{label}</div>"
      ''')

    assert e.message =~ "prop :label has no `doc`."

    e =
      error(~S'''
          slot :inner_block
          template ~PYRO"<div><:slot /></div>"
      ''')

    assert e.message =~ "slot :inner_block has no `doc`."
  end

  @tag dsl_error: :reserved_prop_name
  test "a prop does not use a reserved name" do
    e =
      error(~S'''
          prop :class, :string, doc: "A class."
          template ~PYRO"<div>x</div>"
      ''')

    assert e.message =~ "prop :class uses a name that Pyro reserves."
    assert e.message =~ ":class, :style, :children"
  end

  describe "prop types" do
    @tag dsl_error: :prop_type
    test "a prop has a type that Pyro knows" do
      e =
        error(~S'''
            prop :kind, :atom, doc: "A kind."
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "prop :kind has the type `:atom`."
      assert e.message =~ "use `{:enum, [:a, :b]}`"

      e =
        error(~S'''
            prop :kind, :money, doc: "A kind."
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "prop :kind has the type :money, which Pyro does not know."
    end

    @tag dsl_error: :prop_type
    test "a default fits the type" do
      e =
        error(~S'''
            prop :count, :integer, default: "one", doc: "A count."
            template ~PYRO"<div>{count}</div>"
        ''')

      assert e.message =~ ~s(the default "one" of prop :count does not fit its type)
    end
  end

  describe "slots" do
    @tag dsl_error: :slot_name_clash
    test "a slot does not have the name of a prop" do
      e =
        error(~S'''
            prop :label, :string, doc: "A label."
            slot :label, doc: "A label."
            template ~PYRO"<div><:slot name=\"label\" /></div>"
        ''')

      assert e.message =~ "slot :label has the name of a prop."
    end

    @tag dsl_error: :duplicate_slot
    test "a slot is not named `:slot`, and an entry attribute is not `children`" do
      e =
        error(~S'''
            slot :slot, doc: "A slot."
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "a slot cannot be named `:slot`"

      e =
        error(~S'''
            slot :col, entry: [children: :string], doc: "A column."
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "an entry attribute cannot be named `:children`."
    end

    @tag dsl_error: :unused_slot
    test "a declared slot is rendered" do
      e =
        error(~S'''
            slot :footer, doc: "A footer."
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "slot :footer is declared, but the template does not render it."
      assert e.message =~ ~s(render it with `<:slot name="footer">`.)
    end
  end

  describe "the template" do
    @tag dsl_error: :template_syntax
    test "has no syntax error" do
      e =
        error(~S'''
            template ~PYRO"""
            <div>
              <span>text
            </div>
            """
        ''')

      # The template starts on line 8; `</div>` is on line 11.
      assert e.message =~ "`</div>` does not close `<span>`"
      assert at(e) == {11, 5}
    end

    @tag dsl_error: :template_root
    test "has one root element, without a part" do
      e = error(~S'    template ~PYRO"<div>a</div><div>b</div>"')
      assert e.message =~ "the template has more than one root."

      e = error(~S'    template ~PYRO"<div :part=\"box\">a</div>"')
      assert e.message =~ ~s(the root has `:part="box"`. The root has no part name.)

      e =
        error(~S'''
            prop :open, :boolean, default: false, doc: "Open."
            template ~PYRO"<div :if={open}>a</div>"
        ''')

      assert e.message =~ "the root renders only when `:if` is true"
    end

    @tag dsl_error: :duplicate_part
    test "names a part once" do
      e =
        error(~S'''
            template ~PYRO"""
            <div>
              <span :part="label">a</span>
              <span :part="label">b</span>
            </div>
            """
        ''')

      assert e.message =~ ~s(two elements have `:part="label"`)
      assert at(e) == {11, 7}
    end

    @tag dsl_error: :unknown_focus_part
    test "has the part that `focus_part` names" do
      e =
        error(~S'''
            focus_part :buton
            template ~PYRO"<div><button :part=\"button\">x</button></div>"
        ''')

      assert e.message =~ "`focus_part` names :buton, which the template does not declare."
      assert e.message =~ "Did you mean"
      assert e.message =~ ":button"
    end

    @tag dsl_error: :unknown_reference
    test "names parts that exist in `id_of`" do
      e =
        error(~S'''
            template ~PYRO"<div><button aria-controls={id_of(:panel)}>x</button></div>"
        ''')

      assert e.message =~ "`id_of(:panel)` names no part of the template."
    end
  end

  describe "events" do
    @tag dsl_error: :invalid_event
    test "an event is on a part of the template" do
      e =
        error(~S'''
            event :close, on: {:click, :close}, doc: "Closed."
            template ~PYRO"<div><button :part=\"clos\">x</button></div>"
        ''')

      assert e.message =~
               "event :close is on the part :close, which the template does not declare."
    end

    @tag dsl_error: :invalid_event
    test "an event has a doc, and is not both native and on a part" do
      e =
        error(~S'''
            event :close, on: {:click, :close}
            template ~PYRO"<div><button :part=\"close\">x</button></div>"
        ''')

      assert e.message =~ "event :close has no `doc`."
    end

    @tag dsl_error: :unknown_event
    test "a story handles an event of the component" do
      e =
        error(~S'''
            event :dismiss, on: {:click, :close}, doc: "Dismissed."
            template ~PYRO"<div><button :part=\"close\">x</button></div>"

            stories do
              story :default do
                handles [:dismis]
              end
            end
        ''')

      assert e.message =~ "`handles` names :dismis, which is not an event of the component."
    end
  end

  describe "fragments" do
    @tag dsl_error: :unused_fragment
    test "a fragment is rendered" do
      e =
        error(~S'''
            fragment :row, ~PYRO"<li>x</li>"
            template ~PYRO"<ul>x</ul>"
        ''')

      assert e.message =~ "fragment :row is not rendered by the template."
      assert e.message =~ "render it with `<.row />`"
    end

    @tag dsl_error: :invalid_fragment
    test "an arg is not named like a prop" do
      e =
        error(~S'''
            prop :label, :string, doc: "A label."
            fragment :row, ~PYRO"<li>{label}</li>", args: [label: :string]
            template ~PYRO"<ul><.row label=\"a\" /></ul>"
        ''')

      assert e.message =~
               "fragment :row has the arg :label, which is also the name of a prop, a slot, a state or `id`."
    end
  end

  describe "helpers" do
    @tag dsl_error: :invalid_helper
    test "a helper takes types that a helper can take" do
      e =
        error(~S'''
            helper :ids do
              arg :items, {:list, {:map, [id: :string], open: true}}
              returns {:list, :string}
              doc "The ids."
              body(do: Enum.map(items, fn i -> i.id end))
            end

            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "the helper `ids` takes an open map"
    end

    @tag dsl_error: :invalid_helper
    test "a helper has no two arguments of one name" do
      e =
        error(~S'''
            helper :twice do
              arg :a, :string
              arg :a, :string
              returns :string
              doc "Joined."
              body(do: a <> a)
            end

            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "the helper `twice` has two arguments named `a`."
    end

    @tag dsl_error: :invalid_helper
    test "a helper does not take the name of a function" do
      e =
        error(~S'''
            helper :join do
              arg :a, :string
              returns :string
              doc "Joined."
              body(do: a <> a)
            end

            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "the helper `join` has the name of a function"
    end
  end

  describe "controllers" do
    @tag dsl_error: :invalid_controller
    test "a component has one controller" do
      e =
        error(~S'''
            controller "test/support/exemplars/controller.ts"
            controller "test/support/exemplars/popover.ts"
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "a component has one controller."
    end

    @tag dsl_error: :invalid_controller
    test "a controller is a file beside the component" do
      e =
        error(~S'''
            controller "test/support/exemplars/nope.ts"
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ ~s(the controller "test/support/exemplars/nope.ts" is not a file)
    end

    @tag dsl_error: :unknown_reference
    test "a controller reads declared props" do
      e =
        error(~S'''
            controller "test/support/exemplars/controller.ts", props: [:labl]
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ "the controller reads the prop :labl, which is not declared."
    end
  end

  describe "families" do
    @tag dsl_error: :invalid_family
    test "a component that takes values from a parent has `member_of`" do
      e =
        error(~S'''
            from_parent :selected, {:optional, :string}, doc: "The selected value."
            template ~PYRO"<span>x</span>"
        ''')

      assert e.message =~
               "the component takes values or sends events from a parent, but has no `member_of`."
    end
  end

  describe "messages" do
    @tag dsl_error: :invalid_message
    test "a message is valid and has its own key" do
      e =
        error(~S'''
            messages do
              message :close, "Close", doc: "Close."
              message :close, "Shut", doc: "Shut."
            end

            template ~PYRO"<span>{msg(:close)}</span>"
        ''')

      assert e.message =~ "two messages have the key `close`."

      e =
        error(~S'''
            messages do
              message :close, " ", doc: "Close."
            end

            template ~PYRO"<span>{msg(:close)}</span>"
        ''')

      assert e.message =~ "the message `close` is empty."
    end

    @tag dsl_error: :unknown_message
    test "a template that reads the preferences by key has a message for each" do
      e =
        error(~S'''
            messages do
              message :theme, "Theme", doc: "A preference."
            end

            template ~PYRO"<ul><li :for={pref <- preferences()}>{msg(pref.name)}</li></ul>"
        ''')

      assert e.message =~
               "the template reads the design's preferences with `msg(key)`, but these have no message: light, dark,"
    end
  end

  describe "concepts and icons" do
    @tag dsl_error: :unknown_concept
    test "`concept_defaults` sets a prop that a concept adds" do
      e =
        error(~S'''
            concept_defaults variant: :ghost
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~
               "`concept_defaults` sets :variant, but no concept adds that prop to the component."
    end

    @tag dsl_error: :unknown_icon
    test "a story sets an icon that the design defines" do
      e =
        error(~S'''
            prop :icon, :icon, doc: "An icon."
            template ~PYRO"<div data-icon={icon}>x</div>"

            stories do
              story :default do
                props icon: "minus"
              end
            end
        ''')

      assert e.message =~ ~s(sets :icon to "minus", which does not fit its type)
    end
  end

  describe "a page" do
    @tag dsl_error: :invalid_route
    test "a route starts with `/` and its params are snake_case names" do
      e =
        error(~S'''
            route "batches"
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~ ~s(the route "batches" does not start with `/`.)

      e =
        error(~S'''
            route "/batches/:Id"
            template ~PYRO"<div>x</div>"
        ''')

      assert e.message =~
               ~s(the param `:Id` of the route "/batches/:Id" is not a snake_case name.)
    end

    @tag dsl_error: :invalid_route
    test "a param that is a declared prop is a string" do
      e =
        error(~S'''
            prop :slug, :integer, required?: true, doc: "The slug."
            route "/batches/:slug"
            template ~PYRO"<div>{slug}</div>"
        ''')

      assert e.message =~ "prop :slug is integer; a param of the URL is a string."
    end

    test "a page exports its route, and its params are string props that `param/1` reads" do
      module = Module.concat([unique()])

      Code.compile_string("""
      defmodule #{inspect(module)} do
        use Pyro.Component, design: #{inspect(@design)}

        component :c do
          description "C."
          guide "C."
          route "/batches/:id"
          title "A batch"
          template ~PYRO"<div>{param(:id)}</div>"
        end
      end
      """)

      assert module.route() == "/batches/:id"
      ir = Info.ir(module)
      assert {ir.route, ir.route_params, ir.title} == {"/batches/:id", [:id], "A batch"}
      assert %{type: :string, required: true} = Enum.find(ir.props, &(&1.name == :id))
    end
  end
end
