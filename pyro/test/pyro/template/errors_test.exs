defmodule Pyro.Template.ErrorsTest do
  # The `errors` exemplar: `~PYRO` errors carry the exact line and column
  # of the file, through heredoc indentation and inside expressions, and a
  # template reports every error it has.
  use ExUnit.Case, async: true

  alias Pyro.Dsl.Error

  @design Path.expand("../../support/design.json", __DIR__)

  # A test's `@tag dsl_error:` is the code that every error it gets has.
  setup {Pyro.Test.DslError, :expect_tagged_code}

  # Compiles a component whose `component` section is `body`, and returns
  # the DSL error. The template starts on `line` of the file.
  defp error(body) do
    name = "Pyro.ErrorsTest.C#{System.unique_integer([:positive])}"

    source = """
    defmodule #{name} do
      use Pyro.Component, design: #{inspect(@design)}

      component :c do

        description "C."
        guide "C."
        prop :label, :string, doc: "A label."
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
    Code.compile_string(source, "errors_test.ex")
    flunk("expected a DSL error")
  rescue
    e in Spark.Error.DslError -> Pyro.Test.DslError.assert_tagged_code(e)
  end

  defp at(error), do: {Error.anno_line(error.location), Error.anno_column(error.location)}

  # The IR of a component that compiles.
  defp ir(body) do
    name = "Pyro.ErrorsTest.C#{System.unique_integer([:positive])}"

    source = """
    defmodule #{name} do
      use Pyro.Component, design: #{inspect(@design)}

      component :c do

        description "C."
        guide "C."
        prop :label, :string, doc: "A label."
    #{body}
      end
    end
    """

    [{module, _} | _] = Code.compile_string(source, "errors_test.ex")
    Pyro.Component.Info.ir(module)
  end

  # The `component` body starts on line 9 of the compiled file, indented
  # by 4 columns, so a heredoc's content starts at column 5.
  test "an element with no end tag points at its start" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <span>text
          </div>
          """
      ''')

    assert e.message =~ "`</div>` does not close `<span>` (line 11). Close `<span>` first."
    assert at(e) == {12, 5}
  end

  test "an unknown Pyro attribute points at the attribute" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <span :bold>x</span>
          </div>
          """
      ''')

    assert e.message =~ "`:bold` is not a Pyro attribute"
    assert at(e) == {11, 13}
  end

  test "`:sr-only` with a value that is not a boolean points at it" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <span :sr-only={"yes"}>x</span>
          </div>
          """
      ''')

    assert e.message =~ "takes a boolean"
    assert at(e) == {11, 23}
  end

  test "`:sr-only` on a nested component points at the attribute" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <Pyro.Exemplars.Leaf :sr-only text="x" />
          </div>
          """
      ''')

    assert e.message =~ "`:sr-only` goes on an element, not on a nested component"
    assert at(e) == {11, 28}
  end

  @tag dsl_error: :template_syntax
  test "`:no-format` with a value points at it" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <pre :no-format={true}>x</pre>
          </div>
          """
      ''')

    assert e.message =~ "`:no-format` takes no value: `<pre :no-format>`."
    assert at(e) == {11, 12}
  end

  @tag dsl_error: :template_syntax
  test "`:no-format` on a nested component points at the attribute" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <Pyro.Exemplars.Leaf :no-format text="x" />
          </div>
          """
      ''')

    assert e.message =~ "`:no-format` goes on an element, not on a nested component"
    assert at(e) == {11, 28}
  end

  @tag dsl_error: :template_syntax
  test "a nested component in a `:no-format` element takes no content" do
    e =
      error(~S'''
          template ~PYRO"""
          <div :no-format>
            <Pyro.Exemplars.Leaf text="x">y</Pyro.Exemplars.Leaf>
          </div>
          """
      ''')

    assert e.message =~ "In a `:no-format` element, a nested component takes no content"
    assert at(e) == {11, 7}
  end

  test "a function outside Expr in a helper points at its call" do
    e =
      error(~S'''
          helper :first_of do
            arg :name, :string
            returns :string
            doc "The initials."

            body do
              String.first(name)
            end
          end

          template ~PYRO"<span>{first_of(label || \"\")}</span>"
      ''')

    assert e.message =~ "String.first/1 gives a grapheme in Elixir"
    assert at(e) == {15, 16}
  end

  test "a helper's body gives its declared type" do
    e =
      error(~S'''
          helper :count do
            arg :name, :string
            returns :string
            doc "The count."

            body do
              grapheme_count(name)
            end
          end

          template ~PYRO"<span>{count(label || \"\")}</span>"
      ''')

    assert e.message =~ "gives integer, but it declares string"
  end

  test "a private helper has no examples and is not called by the template" do
    e =
      error(~S'''
          helper :upper do
            arg :name, :string
            returns :string
            private? true
            examples [{["a"], "A"}]

            body do
              upcase(name)
            end
          end

          template ~PYRO"<span>{label}</span>"
      ''')

    assert e.message =~ "the private helper `upper` has examples"

    e =
      error(~S'''
          helper :upper do
            arg :name, :string
            returns :string
            private? true

            body do
              upcase(name)
            end
          end

          template ~PYRO"<span>{upper(label || \"\")}</span>"
      ''')

    assert e.message =~ "`upper/1` is not in Expr"
  end

  test "a helper is one expression, and a removed form says what to write" do
    helper = fn body ->
      error("""
          helper :mix do
            arg :n, :integer
            returns :integer
            doc "A mix."
            body do: #{body}
          end

          template ~PYRO"<span>{label}</span>"
      """)
    end

    assert helper.("Bitwise.bxor(n, 7)").message =~ "`Bitwise.bxor` is not in Expr"
    assert helper.("Enum.reduce([n], 0, &(&1 + &2))").message =~ "is not in Expr"

    e = helper.("(low = n; low + 1)")
    assert e.message =~ "the body of the helper `mix`"
    assert e.message =~ "no `name = value` lines"

    e = helper.("length([n])")
    assert e.message =~ "`length/1` is not in Expr. Use `Enum.count/1`."

    e = helper.("Enum.count(1..n)")
    assert e.message =~ "date_range"
  end

  test "`msg/1` names a message of the component" do
    e =
      error(~S'''
          messages do
            message :close, "Close"
          end

          template ~PYRO"<span>{msg(:clos)}</span>"
      ''')

    assert e.message =~ "`msg(:clos)` names no message. Did you mean `close`?"
  end

  test "messages have their own keys, and a plural has an other variant" do
    e =
      error(~S'''
          messages do
            message :close, "Close"
            message :close, "Shut"
          end

          template ~PYRO"<span>{msg(:close)}</span>"
      ''')

    assert e.message =~ "two messages have the key `close`"

    e =
      error(~S'''
          messages do
            message :count, ".match {$n :integer} one {{{$n} item}}"
          end

          template ~PYRO"<span>{msg(:count)}</span>"
      ''')

    assert e.message =~ "a `.match` needs a `*` variant"
  end

  test "`handled?/1` names a named event" do
    e =
      error(~S'''
          event :dismiss, on: {:click, :close}, doc: "Dismissed."
          template ~PYRO"<div><button :if={handled?(:dismis)} :part=\"close\">x</button></div>"
      ''')

    assert e.message =~ "`handled?(:dismis)` names no event. Did you mean `dismiss`?"

    e =
      error(~S'''
          event :dismiss, on: {:click, :close}, doc: "Dismissed."
          template ~PYRO"<div><button :part=\"close\">x</button></div>"

          stories do
            story :default do
              handles [:close]
            end
          end
      ''')

    assert e.message =~ "`handles` names :close, which is not an event of the component"
  end

  test "`handles` drops an entry of a slot by a key of the detail" do
    e =
      error(~S'''
          event :remove, detail: [id: :string], doc: "Removed."
          slot :item, doc: "The items."
          template ~PYRO"<ul><:slot name=\"item\" /></ul>"

          stories do
            story :default do
              handles remove: {:drop, :items, :id}
            end
          end
      ''')

    assert e.message =~ "`handles remove: {:drop, :items, ...}` names no slot :items"

    e =
      error(~S'''
          event :remove, detail: [id: :string], doc: "Removed."
          slot :item, doc: "The items."
          template ~PYRO"<ul><:slot name=\"item\" /></ul>"

          stories do
            story :default do
              handles remove: {:drop, :item, :value}
            end
          end
      ''')

    assert e.message =~ "`handles remove: {:drop, ..., :value}`: the event's detail has no :value"
  end

  @tag dsl_error: :unknown_story_frame
  test "a story's frame is one of the frames that Studio renders" do
    e =
      error(~S'''
          template ~PYRO"<li>{label}</li>"

          stories do
            story :default do
              props label: "Batches"
              frame "ull"
            end
          end
      ''')

    assert e.message =~
             ~s(story :default has the frame "ull", which is not one of "ul", "ol", "menu")

    assert e.message =~ ~s(Did you mean)
  end

  describe "set_props in a behavior" do
    @tag dsl_error: :unknown_story_value
    test "sets a prop of the component" do
      e =
        error(~S'''
            template ~PYRO"<div>{label}</div>"

            stories do
              story :default do
                props label: "Batches"
              end
            end

            conformance do
              behavior "the label changes" do
                set_props labl: "Recipes"
              end
            end
        ''')

      assert e.message =~ "`set_props` sets the unknown prop :labl"
      assert e.message =~ "Did you mean"
    end

    @tag dsl_error: :unknown_story_value
    test "sets a value of the prop's type" do
      e =
        error(~S'''
            template ~PYRO"<div>{label}</div>"

            stories do
              story :default do
                props label: "Batches"
              end
            end

            conformance do
              behavior "the label changes" do
                set_props label: 3
              end
            end
        ''')

      assert e.message =~ "`set_props` sets :label to 3, which does not fit its type"
    end
  end

  test "an event of a nested component is one of its events" do
    e =
      error(~S'''
          event :reveal, doc: "Revealed."
          template ~PYRO"<div><Pyro.Exemplars.NativeRoot label=\"Show\" :on-press={emit(:reveal)} /></div>"
      ''')

    assert e.message =~ "Pyro.Exemplars.NativeRoot has no event `press`"
  end

  test "`:for` is not with `:if`" do
    e =
      error(~S'''
          template ~PYRO"<div><span :for={i <- 0..2} :if={true}>x</span></div>"
      ''')

    assert e.message =~ "cannot have both `:for` and `:if`"
  end

  test "`variant_icon/2` takes a variant of a concept" do
    e =
      error(~S'''
          template ~PYRO"<span data-icon={variant_icon(:mood, :neutral)}>x</span>"
      ''')

    assert e.message =~ "names no concept of the design"

    e =
      error(~S'''
          prop :size, {:enum, [:sm, :md]}, default: :sm, doc: "A size."
          template ~PYRO"<span data-icon={variant_icon(:status, size)}>x</span>"
      ''')

    assert e.message =~ "takes a variant of :status"
  end

  test "`id_of/1` names a part of the template" do
    e =
      error(~S'''
          template ~PYRO"<div><button aria-controls={id_of(:panel)}>x</button></div>"
      ''')

    assert e.message =~ "`id_of(:panel)` names no part of the template"
  end

  test "an event with a detail is emitted with it" do
    e =
      error(~S'''
          event :page, detail: [page: :integer], doc: "A page."
          template ~PYRO"<div><button :on-click={emit(:page)}>x</button></div>"
      ''')

    assert e.message =~ "event :page has a detail: write `emit(:page, page: ...)`"

    e =
      error(~S'''
          event :page, detail: [page: :integer], doc: "A page."
          template ~PYRO"<div><button :on-click={emit(:page, page: \"one\")}>x</button></div>"
      ''')

    assert e.message =~ "The detail `page` of :page is integer, but this is string"
  end

  test "a state is read only in attributes, and an action names one" do
    e =
      error(~S'''
          state :open, :boolean, default: true, doc: "Open."
          template ~PYRO"<div><span :if={open} :part=\"x\">x</span></div>"
      ''')

    assert e.message =~ "`:if` reads a state"

    e =
      error(~S'''
          template ~PYRO"<div><button :part=\"x\" :on-click={toggle()}>x</button></div>"
      ''')

    assert e.message =~ "`toggle()` names no action"
  end

  test "a controller emits declared events, and `props:` needs its `update`" do
    e =
      error(~S"""
          controller "test/support/exemplars/popover.ts", emits: [:close]
          template ~PYRO"<div>x</div>"
      """)

    assert e.message =~ "the controller emits :close, which is not an event"

    e =
      error(~S"""
          controller "test/support/exemplars/controller.ts", props: [:label]
          template ~PYRO"<div>x</div>"
      """)

    assert e.message =~ "exports no `update`"
  end

  test "a nested component's event goes to an exported function, with a detail it can read" do
    e =
      error(~S"""
          controller "test/support/exemplars/nested_controller.ts"
          template ~PYRO"<div><Pyro.Exemplars.Handled :on-undo={controller(:other)} /></div>"
      """)

    assert e.message =~ "`controller(:other)` names no exported function"

    e =
      error(~S"""
          controller "test/support/exemplars/nested_controller.ts"
          template ~PYRO"<div><Pyro.Exemplars.Details :on-page={controller(:picked)} /></div>"
      """)

    assert e.message =~
             "Pyro.Exemplars.Details's event `page` sends a detail made in the LiveView render"
  end

  test "a message is MessageFormat 2 with variables, and `msg` gives them" do
    e =
      error(~S"""
          messages do
            message :page, "Page {page}", doc: "A page."
          end

          template ~PYRO"<div>{msg(:page, page: 1)}</div>"
      """)

    assert e.message =~ "`{page}` is not a variable such as `{$page :integer}`"

    e =
      error(~S"""
          messages do
            message :page, "Page {$page :integer}", doc: "A page."
          end

          template ~PYRO"<div>{msg(:page)}</div>"
      """)

    assert e.message =~ "the message :page has variables: write `msg(:page, page: ...)`"

    e =
      error(~S"""
          messages do
            message :page, "Page {$page :integer}", doc: "A page."
          end

          template ~PYRO"<div>{msg(:page, page: label)}</div>"
      """)

    assert e.message =~ "The variable `page` of the message :page is integer"
  end

  test "`:for` goes over a list or a range, and `target_value()` is read in a detail" do
    e =
      error(~S"""
          template ~PYRO"<ul><li :for={x <- label}>{x}</li></ul>"
      """)

    assert e.message =~ "goes over a list or a range, but this is"

    e =
      error(~S"""
          template ~PYRO"<div>{target_value()}</div>"
      """)

    assert e.message =~ "is read only in the detail of an `:on-*` event"

    e =
      error(~S"""
          event :size, detail: [size: :string], doc: "A size."
          template ~PYRO"<div><input :on-change={emit(:size, size: target_value())} /></div>"
      """)

    assert e.message =~ "needs a `:part`"
  end

  test "a helper's name is snake_case, with no `?`" do
    e =
      error(~S'''
          helper :choice? do
            arg :n, :integer
            returns :boolean
            doc "A choice."

            body do
              n > 1
            end
          end

          template ~PYRO"<span>{label}</span>"
      ''')

    assert e.message =~ "is not a TypeScript name"
  end

  test "a template that reads the preferences by key has a message for each" do
    e =
      error(~S'''
          messages do
            message :theme, "Theme", doc: "A preference."
          end

          template ~PYRO"<ul><li :for={pref <- preferences()}>{msg(pref.name)}</li></ul>"
      ''')

    assert e.message =~ "these have no message: light, dark"
  end

  test "a component that takes values from a parent says which parent" do
    e =
      error(~S'''
          from_parent :selected, {:optional, :string}, doc: "The selected value."
          template ~PYRO"<span>{label}</span>"
      ''')

    assert e.message =~ "has no `member_of`"
  end

  test "a `case` in a helper is not in Expr, and says to write `if`" do
    e =
      error(~S'''
          helper :first do
            arg :words, {:list, :string}
            returns :string
            doc "The first word."

            body do
              case words do
                [word | _] -> word
              end
            end
          end

          template ~PYRO"<span>{label}</span>"
      ''')

    assert e.message =~ "`case` is not in Expr. Write `if`"
  end

  test "a call of a function that is not a helper is not in Expr" do
    e =
      error(~S'''
          prop :count, :integer, default: 0, doc: "A count."
          template ~PYRO"<span>{monogram(count)}</span>"
      ''')

    assert e.message =~ "`monogram/1` is not in Expr"
  end

  test "a call of a function checks its arguments" do
    e =
      error(~S'''
          prop :count, :integer, default: 0, doc: "A count."
          template ~PYRO"<span>{initials(count)}</span>"
      ''')

    assert e.message =~
             "Argument 1 (`name`) of the function `initials` is integer, but it takes string."

    e =
      error(~S'''
          template ~PYRO"<span>{initials(label, 1)}</span>"
      ''')

    assert e.message =~ "initials"
    assert e.message =~ "1 argument"

    # A type variable takes the type of the first argument that binds it.
    e =
      error(~S'''
          prop :items, {:list, :string}, default: [], doc: "Items."
          template ~PYRO"<span>{Enum.count(list_insert(items, 0, 1))}</span>"
      ''')

    assert e.message =~ "list_insert"
  end

  test "`*` only selects the children of the root" do
    e =
      error(~S'''
          template ~PYRO"<span>x</span>"

          style ~CSS"""
          * + * {
            margin: 0;
          }
          """
      ''')

    assert e.message =~ "is outside the expected structure"
  end

  test "an expression error on a later line of a heredoc points at its character" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <span title={label <> }>x</span>
          </div>
          """
      ''')

    assert e.message =~ "Expression syntax"
    {line, column} = at(e)
    assert line == 11
    assert column in 26..28
  end

  test "a one-line sigil points after `~PYRO\"`" do
    e =
      error(~S'''
          template ~PYRO"<div><b :nope>x</b></div>"
      ''')

    assert e.message =~ "`:nope` is not a Pyro attribute"
    assert at(e) == {9, 28}
  end

  test "every syntax error of a template is reported" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <span :one>x</span>
            <span :two>y</span>
          </div>
          """
      ''')

    assert e.message =~ "the template has 2 errors"
    assert e.message =~ "line 11, column 13"
    assert e.message =~ "line 12, column 13"
  end

  test "a truthiness condition is a type error with the fix" do
    e =
      error(~S'''
          template ~PYRO"""
          <div>
            <span :if={label}>x</span>
          </div>
          """
      ''')

    assert e.message =~ "is string or nil, not a boolean. Write `label != nil`."
    assert at(e) == {11, 18}
  end

  test "an unknown name is a type error with a suggestion" do
    e =
      error(~S'''
          template ~PYRO"""
          <div title={lable}></div>
          """
      ''')

    assert e.message =~ "`lable` is not a prop of the component. Did you mean `label`?"
    assert at(e) == {10, 17}
  end

  test "the default slot has no fallback" do
    e =
      error(~S'''
          slot :inner_block, doc: "The text."

          template ~PYRO"<div><:slot>{label}</:slot></div>"
      ''')

    assert e.message =~ "the default slot cannot have a fallback"
    assert at(e) == {11, 25}
  end

  test "a function that differs between Elixir and JS names the fix" do
    e =
      error(~S'''
          template ~PYRO"""
          <div title={String.length(label)}></div>
          """
      ''')

    assert e.message =~ "String.length/1 counts graphemes in Elixir and UTF-16 units in JS"
    assert {10, _} = at(e)
  end

  test "a nested component's event pushed in the LiveView render takes no detail from the parent" do
    e =
      error(~S'''
          event :go, detail: [to: :integer], doc: "Go."
          template ~PYRO'<div><Pyro.Exemplars.Details :on-page={emit(:go, to: 1)} /></div>'
      ''')

    assert e.message =~
             "Pyro.Exemplars.Details's event `page` sends a detail made in the LiveView render"
  end

  describe "uid/0" do
    @tag dsl_error: :template_type
    test "is read only where an event fires or an action runs" do
      e =
        error(~S'''
            template ~PYRO"""
            <div title={uid()}></div>
            """
        ''')

      assert e.message =~ "`uid()` makes a new id when an event fires"
      assert {10, _} = at(e)
    end

    @tag dsl_error: :template_type
    test "is on an element with a part, which LiveView's hook finds" do
      e =
        error(~S'''
            event :add, detail: [id: :string], doc: "Added."
            template ~PYRO"""
            <div><button type="button" :on-click={emit(:add, id: uid())}>Add</button></div>
            """
        ''')

      assert e.message =~ "reads `target_value()` or `uid()` needs a `:part`"
    end
  end

  describe "detail/1" do
    @tag dsl_error: :template_type
    test "is read only where a nested component's event is fired" do
      e =
        error(~S'''
            template ~PYRO"""
            <div title={detail(:id)}></div>
            """
        ''')

      assert e.message =~ "`detail(:id)` reads the detail of a nested component's event"
      assert {10, _} = at(e)
    end

    @tag dsl_error: :template_type
    test "names a field of the child's detail" do
      e =
        error(~S'''
            event :go, detail: [to: :integer], doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={emit(:go, to: detail(:page))} /></div>'
        ''')

      assert e.message =~
               "Pyro.Exemplars.TargetValue's event `size` has no detail `page`. Its detail is: `size`."
    end

    @tag dsl_error: :template_type
    test "is typed by the child's detail" do
      e =
        error(~S'''
            event :go, detail: [to: :string], doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={emit(:go, to: detail(:size))} /></div>'
        ''')

      assert e.message =~ "The detail `to` of :go is string, but this is integer."
    end

    @tag dsl_error: :template_type
    test "reads nothing of the render in the same value" do
      e =
        error(~S'''
            event :go, detail: [to: :boolean], doc: "Go."
            prop :limit, :integer, default: 1, doc: "A limit."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={emit(:go, to: detail(:size) > limit)} /></div>'
        ''')

      assert e.message =~ "The detail `to` reads `detail(...)` and also a prop"
    end

    @tag dsl_error: :template_type
    test "needs a child event with a detail" do
      e =
        error(~S'''
            event :go, detail: [to: :string], doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.Handled :on-undo={emit(:go, to: detail(:id))} /></div>'
        ''')

      assert e.message =~ "Pyro.Exemplars.Handled's event `undo` has none"
    end
  end

  describe "an if or cond on detail/1 that picks the event" do
    @tag dsl_error: :template_type
    test "types each branch against its own event" do
      e =
        error(~S'''
            event :go, detail: [to: :string], doc: "Go."
            event :stop, doc: "Stop."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={if detail(:size) > 10, do: emit(:go, to: detail(:size)), else: emit(:stop)} /></div>'
        ''')

      assert e.message =~ "The detail `to` of :go is string, but this is integer."
    end

    @tag dsl_error: :template_type
    test "tests only the child's detail" do
      e =
        error(~S'''
            event :go, doc: "Go."
            prop :limit, :integer, default: 1, doc: "A limit."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={if detail(:size) > limit, do: emit(:go)} /></div>'
        ''')

      assert e.message =~ "The condition that picks the event reads a prop"
    end

    @tag dsl_error: :template_type
    test "fires no event only in the last branch" do
      e =
        error(~S'''
            event :go, doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={if detail(:size) > 1, do: nil, else: emit(:go)} /></div>'
        ''')

      assert e.message =~ "Only the last branch fires no event"
    end

    @tag dsl_error: :template_type
    test "ends a cond with true" do
      e =
        error(~S'''
            event :go, doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={cond do detail(:size) > 1 -> emit(:go) end} /></div>'
        ''')

      assert e.message =~ "ends with `true ->`"
    end

    @tag dsl_error: :template_type
    test "has emits in its branches" do
      e =
        error(~S'''
            event :go, doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.TargetValue id={id_of(:x)} :on-size={if detail(:size) > 1, do: emit(:go), else: "no"} /></div>'
        ''')

      assert e.message =~ "A branch that picks the event is `emit(...)`, or `nil` for none."
    end

    @tag dsl_error: :template_type
    test "needs a child event with a detail" do
      e =
        error(~S'''
            event :go, doc: "Go."
            template ~PYRO'<div><Pyro.Exemplars.Handled :on-undo={if true, do: emit(:go)} /></div>'
        ''')

      assert e.message =~ "Pyro.Exemplars.Handled's event `undo` has none"
    end
  end

  describe "form_field" do
    @tag dsl_error: :invalid_form_field
    test "fills a required prop" do
      e =
        error(~S'''
            prop :name, :string, required?: true, doc: "Name."
            form_field name: :name
            template ~PYRO'<div><input id={id_of(:control)} :part="control" name={name} /></div>'
        ''')

      assert e.message =~ "which is required"
    end

    @tag dsl_error: :invalid_form_field
    test "fills errors into a prop of another type" do
      e =
        error(~S'''
            prop :errors, :string, doc: "Errors."
            form_field errors: :errors
            template ~PYRO'<div><input id={id_of(:control)} :part="control" title={errors} /></div>'
        ''')

      assert e.message =~ "not `{:list, :string}`"
    end

    @tag dsl_error: :invalid_form_field
    test "needs an id" do
      e =
        error(~S'''
            prop :name, :string, doc: "Name."
            form_field name: :name
            template ~PYRO'<input name={name} />'
        ''')

      assert e.message =~ "the template reads no id"
    end

    @tag dsl_error: :invalid_form_field
    test "has an unknown key" do
      e =
        error(~S'''
            form_field label: :label
            template ~PYRO'<div><input id={id_of(:control)} :part="control" /></div>'
        ''')

      assert e.message =~ "has the key :label"
    end
  end

  describe "field" do
    @errors ~S'''
        prop :errors, {:list, :string}, default: [], doc: "Errors."
    '''

    @tag dsl_error: :invalid_field
    test "names a frame that is not a field frame" do
      e =
        error(
          @errors <>
            ~S'''
                field :control, frame: Pyro.Exemplars.Leaf
                template ~PYRO'<div><input :part="control" /></div>'
            '''
        )

      assert e.message =~ "which has no `for`"
    end

    @tag dsl_error: :invalid_field
    test "sets an attribute that the part sets itself" do
      e =
        error(
          @errors <>
            ~S'''
                field :control, frame: Pyro.Exemplars.FieldFrame
                template ~PYRO'<div><input :part="control" id="x" /></div>'
            '''
        )

      assert e.message =~ "sets the attribute `id` of the part :control"
    end

    @tag dsl_error: :invalid_field
    test "names a part that does not exist" do
      e =
        error(
          @errors <>
            ~S'''
                field :input, frame: Pyro.Exemplars.FieldFrame
                template ~PYRO'<div><input :part="control" /></div>'
            '''
        )

      assert e.message =~ "names :input, which is not an element"
    end

    @tag dsl_error: :invalid_field
    test "needs the errors" do
      e =
        error(~S'''
            field :control, frame: Pyro.Exemplars.FieldFrame
            template ~PYRO'<div><input :part="control" /></div>'
        ''')

      assert e.message =~ "which is not a `{:list, :string}` prop"
    end

    @tag dsl_error: :invalid_field
    test "names a part in a fragment as also describing the control" do
      e =
        error(
          @errors <>
            ~S'''
                field :control, frame: Pyro.Exemplars.FieldFrame, also: [:unit]
                fragment :unit, ~PYRO'<span :part="unit">l</span>'
                template ~PYRO'<div><input :part="control" /><.unit /></div>'
            '''
        )

      assert e.message =~ "names a part in a fragment"
    end

    @tag dsl_error: :invalid_field
    test "takes no also on a group" do
      e =
        error(
          @errors <>
            ~S'''
                field :control, frame: Pyro.Exemplars.FieldFrame, group: true, also: [:unit]
                template ~PYRO'<div><input :part="control" /><span :part="unit">l</span></div>'
            '''
        )

      assert e.message =~ "takes no `also:`"
    end

    @tag dsl_error: :invalid_field
    test "shows a value in view mode only with view" do
      e =
        error(
          @errors <>
            ~S'''
                field :control do
                  frame Pyro.Exemplars.FieldFrame

                  display do
                    label
                  end
                end

                template ~PYRO'<div><input :part="control" /></div>'
            '''
        )

      assert e.message =~ "takes `display` and `masked` only with `view`"
    end

    @tag dsl_error: :invalid_field
    test "needs a string value or a display in view mode" do
      e =
        error(
          @errors <>
            ~S'''
                field :control, frame: Pyro.Exemplars.FieldFrame, view: Pyro.Exemplars.FieldValue
                template ~PYRO'<div><input :part="control" /></div>'
            '''
        )

      assert e.message =~ "has no string `value`"
    end

    @tag dsl_error: :invalid_field
    test "shows the value with a component that takes a label and a value" do
      e =
        error(
          @errors <>
            ~S'''
                prop :value, :string, doc: "The value."
                field :control, frame: Pyro.Exemplars.FieldFrame, view: Pyro.Exemplars.FieldFrame
                template ~PYRO'<div><input :part="control" /></div>'
            '''
        )

      assert e.message =~ "which has no string `value` prop"
    end
  end

  describe "action steps" do
    @tag dsl_error: :unknown_state
    test "focus a part that does not exist" do
      e =
        error(~S'''
            state :open, :boolean, default: false, doc: "Open."
            action :show do
              set :open, true
              focus :panel
            end
            template ~PYRO'<div><button :part="b" hidden={open} :on-click={show()}>A</button></div>'
        ''')

      assert e.message =~ "names the part :panel, which is not an element"
    end

    @tag dsl_error: :unknown_state
    test "reset a part that is not a form" do
      e =
        error(~S'''
            state :open, :boolean, default: false, doc: "Open."
            action :show do
              reset :b
              set :open, true
            end
            template ~PYRO'<div><button :part="b" hidden={open} :on-click={show()}>A</button></div>'
        ''')

      assert e.message =~ "needs the part :b to be an `<form>`"
    end

    @tag dsl_error: :unknown_state
    test "guard with a value that is not a boolean" do
      e =
        error(~S'''
            state :open, :boolean, default: false, doc: "Open."
            action :show do
              guard value_of(:i)
              set :open, true
            end
            template ~PYRO'<div><input :part="i" hidden={open} :on-input={show()} /></div>'
        ''')

      assert e.message =~ "guards with string, not a boolean"
    end

    @tag dsl_error: :unknown_state
    test "an action's value with a name of the generated code" do
      e =
        error(~S'''
            state :open, :string, default: "", doc: "Open."
            action :show do
              arg :id, :string
              set :open, id
            end
            template ~PYRO'<div><button :part="b" :on-click={show("a")}>A</button></div>'
        ''')

      assert e.message =~ "action :show takes :id, a name of the generated code"
    end

    @tag dsl_error: :template_type
    test "an action that takes values, called without them" do
      e =
        error(~S'''
            state :open, :string, default: "", doc: "Open."
            action :show do
              arg :key, :string
              set :open, key
            end
            template ~PYRO'<div><button :part="b" :on-click={show()}>A</button></div>'
        ''')

      assert e.message =~ "`show()` takes `key`: write `show(key)`"
    end

    @tag dsl_error: :template_type
    test "an action called with a value of another type" do
      e =
        error(~S'''
            state :open, :string, default: "", doc: "Open."
            action :show do
              arg :key, :string
              set :open, key
            end
            template ~PYRO'<div><button :part="b" :on-click={show(1)}>A</button></div>'
        ''')

      assert e.message =~ "The value `key` of `show` is string, but this is integer"
    end

    @tag dsl_error: :template_type
    test "an action called with too many values" do
      e =
        error(~S'''
            state :open, :string, default: "", doc: "Open."
            action :show do
              arg :key, :string
              set :open, key
            end
            template ~PYRO'<div><button :part="b" :on-click={show("a", "b")}>A</button></div>'
        ''')

      assert e.message =~ "`show` takes 1 value(s) (`key`), but the call gives 2"
    end

    @tag dsl_error: :template_type
    test "value_of outside an action" do
      e =
        error(~S'''
            template ~PYRO'<div title={value_of(:i)}><input :part="i" /></div>'
        ''')

      assert e.message =~ "read only in the steps of an `action`"
    end

    @tag dsl_error: :template_type
    test "escape is a key of `:keys`" do
      e =
        error(~S'''
            event :close, doc: "Close."
            template ~PYRO'<div><input :part="i" :on-escape={emit(:close)} /></div>'
        ''')

      assert e.message =~
               ~s[`:on-escape` is gone: Escape is a key of `:keys`, such as `:keys="Escape -> emit(:close)"`]
    end
  end

  describe "emit modifiers" do
    @tag dsl_error: :template_type
    test "a debounce without a time" do
      e =
        error(~S'''
            event :go, doc: "Go."
            template ~PYRO'<div><button :on-click={emit(:go) |> debounce(:soon)}>Go</button></div>'
        ''')

      assert e.message =~ "`debounce/1` takes a number of milliseconds"
    end

    @tag dsl_error: :template_type
    test "then_focus names a part that does not exist" do
      e =
        error(~S'''
            event :go, doc: "Go."
            template ~PYRO'<div><button :on-click={emit(:go) |> then_focus(:next)}>Go</button></div>'
        ''')

      assert e.message =~ "`then_focus(:next)` names a part"
    end

    @tag dsl_error: :template_type
    test "a modifier of an action" do
      e =
        error(~S'''
            state :open, :boolean, default: false, doc: "Open."
            action :show do
              set :open, true
            end
            template ~PYRO'<div><button :part="b" hidden={open} :on-click={show() |> throttle(100)}>Go</button></div>'
        ''')

      assert e.message =~ "follow an `emit(...)`"
    end
  end

  describe "behavior targets in a slotted component" do
    @slotted ~S'''
        slot :inner_block, doc: "The children."
        template ~PYRO'<div><:slot /></div>'

        stories do
          story :default do
            slots inner_block: [{Pyro.Exemplars.Leaf, [text: "a", value: "a"], []}]
          end
        end
    '''

    @tag dsl_error: :invalid_expectation
    test "names a module that is not a component" do
      e =
        error(
          @slotted <>
            ~S'''
                conformance do
                  behavior "hover" do
                    hover in: {String, "a"}
                  end
                end
            '''
        )

      assert e.message =~ "`in:` names String, which is not a component"
    end

    @tag dsl_error: :invalid_expectation
    test "names a part the component does not declare" do
      e =
        error(
          @slotted <>
            ~S'''
                conformance do
                  behavior "click" do
                    click part: :close, in: {Pyro.Exemplars.Leaf, "a"}
                  end
                end
            '''
        )

      assert e.message =~ "the part :close of Pyro.Exemplars.Leaf"
    end

    @tag dsl_error: :invalid_expectation
    test "names a value no child has" do
      e =
        error(
          @slotted <>
            ~S'''
                conformance do
                  behavior "hover" do
                    hover in: {Pyro.Exemplars.Leaf, "b"}
                  end
                end
            '''
        )

      assert e.message =~ "the story has no Pyro.Exemplars.Leaf with the value \"b\""
    end
  end

  describe "drag steps" do
    @dragged ~S'''
        template ~PYRO'<div><span :part="item">A</span><span :part="zone">B</span></div>'

        stories do
          story :default do
          end
        end
    '''

    @tag dsl_error: :invalid_expectation
    test "a drag names where it goes" do
      e =
        error(
          @dragged <>
            ~S'''
                conformance do
                  behavior "drag" do
                    drag part: :item
                  end
                end
            '''
        )

      assert e.message =~ "`drag` takes the element where it goes"
    end

    @tag dsl_error: :invalid_expectation
    test "a point is two fractions" do
      e =
        error(
          @dragged <>
            ~S'''
                conformance do
                  behavior "drag" do
                    drag part: :item, to: [part: :zone], at: 0.5
                  end
                end
            '''
        )

      assert e.message =~ "`at: 0.5` is not a point"
    end

    @tag dsl_error: :invalid_expectation
    test "where takes attributes" do
      e =
        error(
          @dragged <>
            ~S'''
                conformance do
                  behavior "attrs" do
                    attrs part: :zone, where: "x", data_on: true
                  end
                end
            '''
        )

      assert e.message =~ "`where:` takes attributes"
    end
  end

  describe "modal" do
    @modal_ok ~S'''
        prop :open, :boolean, default: false, doc: "Open."
        event :dismiss, detail: [reason: :string], doc: "Dismissed."
    '''

    @tag dsl_error: :invalid_modal
    test "names a part that is not a dialog" do
      e =
        error(
          @modal_ok <>
            ~S'''
                modal on: :panel
                template ~PYRO'<div><div :part="panel">{label}</div></div>'
            '''
        )

      assert e.message =~ "only a `<dialog>` can be modal"
    end

    @tag dsl_error: :invalid_modal
    test "names an unknown part" do
      e =
        error(
          @modal_ok <>
            ~S'''
                modal on: :sheet
                template ~PYRO'<div><dialog :part="panel">{label}</dialog></div>'
            '''
        )

      assert e.message =~ "`modal` names :sheet, which is not a part of the template"
    end

    @tag dsl_error: :invalid_modal
    test "needs a boolean open prop" do
      e =
        error(~S'''
            prop :shown, :string, doc: "Shown."
            event :dismiss, detail: [reason: :string], doc: "Dismissed."
            modal on: :panel, open: :shown
            template ~PYRO'<div><dialog :part="panel">{label}</dialog></div>'
        ''')

      assert e.message =~ "the prop :shown, which is not a boolean prop"
    end

    @tag dsl_error: :invalid_modal
    test "needs a dismiss event whose reason takes escape and outside" do
      e =
        error(~S'''
            prop :open, :boolean, default: false, doc: "Open."
            event :dismiss, detail: [reason: {:enum, [:close]}], doc: "Dismissed."
            modal on: :panel
            template ~PYRO'<div><dialog :part="panel">{label}</dialog></div>'
        ''')

      assert e.message =~ "with a `reason` of \"escape\" or \"outside\""
    end

    test "keeps the dialog's open attribute in LiveView" do
      c =
        ir(
          @modal_ok <>
            ~S'''
                modal on: :panel
                template ~PYRO'<div><dialog :part="panel">{label}</dialog></div>'
            '''
        )

      assert c.uses_id

      assert [%Pyro.Template.Element{children: [%Pyro.Template.Element{keep: ["open"]}]}] =
               c.template
    end
  end

  describe "roving" do
    @roving_template ~S'''
        template ~PYRO'<div><ul :part="list"><li :part="item" tabindex="-1" data-id="a">{label}</li></ul></div>'
    '''

    @tag dsl_error: :invalid_roving
    test "the keyword form names the block form" do
      e = error("    roving on: :list, items: :item\n" <> @roving_template)
      assert e.message =~ "`roving` takes a name and a block now"
      assert e.message =~ "click_on_focus true"
    end

    @tag dsl_error: :invalid_roving
    test "an unknown layout" do
      e =
        error(
          ~S'''
              roving :items do
                on :list
                items :item
                layout :spiral
              end
          ''' <> @roving_template
        )

      assert e.message =~
               "takes a `layout` of :list, :grid, :lanes, :cells, :tree or `{:grid, n}`"
    end

    @tag dsl_error: :invalid_roving
    test "an activate event without an id" do
      e =
        error(
          ~S'''
              event :open, detail: [key: :string], doc: "Opened."
              roving :items do
                on :list
                items :item
                activate :open
              end
          ''' <> @roving_template
        )

      assert e.message =~ "sends :open with the detail `[id: :string]`"
    end

    @tag dsl_error: :invalid_roving
    test "past_edge needs a tab stop and a list or a grid" do
      e =
        error(
          ~S'''
              event :edge, detail: [], doc: "Past the edge."
              roving :items do
                on :list
                items :item
                past_edge :edge
              end
          ''' <> @roving_template
        )

      assert e.message =~ "`past_edge` needs `tab_stop true`"

      e =
        error(
          ~S'''
              event :edge, detail: [], doc: "Past the edge."
              roving :items do
                on :list
                items :item
                tab_stop true
                layout :tree
                past_edge :edge
              end
          ''' <> @roving_template
        )

      assert e.message =~ "`past_edge` is for a `:list` or a `:grid`, not a :tree"
    end

    @tag dsl_error: :invalid_roving
    test "expand is for a tree" do
      e =
        error(
          ~S'''
              event :toggle, detail: [id: :string, expanded: :boolean], doc: "Toggled."
              roving :items do
                on :list
                items :item
                expand :toggle
              end
          ''' <> @roving_template
        )

      assert e.message =~ "`expand` is for a `:tree`, not a :list"
    end

    @tag dsl_error: :invalid_roving
    test "an unknown part, and a repeated name" do
      e =
        error(
          ~S'''
              roving :items do
                on :menu
                items :item
              end
          ''' <> @roving_template
        )

      assert e.message =~ "names :menu, which is not a part of the template"

      e =
        error(
          ~S'''
              roving :items do
                on :list
                items :item
              end
              roving :items do
                items :focusable
              end
          ''' <> @roving_template
        )

      assert e.message =~ "two rovings are named :items"
    end
  end

  describe "active_descendant" do
    @active_template ~S'''
        template ~PYRO'<div><input :part="search" /><ul :part="list" role="listbox"><li role="option" data-value="a">{label}</li></ul></div>'
    '''

    @tag dsl_error: :invalid_active_descendant
    test "names a part that does not exist" do
      e =
        error(
          ~S'''
              active_descendant :list do
                control :query
              end
          ''' <> @active_template
        )

      assert e.message =~ "names :query as `control`, which is not a part of the template"
    end

    @tag dsl_error: :invalid_active_descendant
    test "a choose event without an id" do
      e =
        error(
          ~S'''
              event :run, detail: [key: :string], doc: "Run."
              active_descendant :list do
                control :search
                choose :run
              end
          ''' <> @active_template
        )

      assert e.message =~ "sends :run with the detail `[id: :string]`"
    end
  end

  describe "announce" do
    @tag dsl_error: :invalid_announce
    test "a part that sets role itself" do
      e =
        error(~S'''
            announce :status
            template ~PYRO'<div><p :part="status" role="status">{label}</p></div>'
        ''')

      assert e.message =~ "sets `role`, which the part sets itself"
    end
  end

  describe "keep_focus" do
    @tag dsl_error: :invalid_keep_focus
    test "a fallback that is not a part" do
      e =
        error(~S'''
            keep_focus :list do
              fallback :add
            end
            template ~PYRO'<div><ul :part="list"><li data-value="a">{label}</li></ul></div>'
        ''')

      assert e.message =~ "falls back to :add, which is not a part of the template"
    end
  end

  describe "describe" do
    @tag dsl_error: :invalid_describe
    test "by a part that is not in the template" do
      e =
        error(~S'''
            describe :input, by: :error
            template ~PYRO'<div><input :part="input" type="text" /></div>'
        ''')

      assert e.message =~ "names :error, which is not an element of the template"
    end

    @tag dsl_error: :invalid_describe
    test "by a part that is always hidden" do
      e =
        error(~S'''
            describe :input, by: :error
            template ~PYRO'<div><input :part="input" type="text" /><p :part="error" hidden>{label}</p></div>'
        ''')

      assert e.message =~ "the part :error is always hidden"
    end

    @tag dsl_error: :invalid_describe
    test "a part that sets aria-describedby itself" do
      e =
        error(~S'''
            describe :input, by: :error
            template ~PYRO'<div><input :part="input" type="text" aria-describedby="x" /><p :part="error">{label}</p></div>'
        ''')

      assert e.message =~ "sets `aria-describedby` of the part :input, which sets it itself"
    end
  end

  describe "zoom_keys and scroll_range" do
    @tag dsl_error: :invalid_zoom_keys
    test "a zoom on a prop that is not an enum" do
      e =
        error(~S'''
            event :label, detail: [label: :string], doc: "Zoomed."
            zoom_keys :label do
              items :day
            end
            template ~PYRO'<div><button :part="day" type="button">{label}</button></div>'
        ''')

      assert e.message =~ "names :label, which is not an enum prop"
    end

    @tag dsl_error: :invalid_zoom_keys
    test "a zoom without its event" do
      e =
        error(~S'''
            prop :zoom, {:enum, [:day, :week]}, default: :day, doc: "The scale."
            zoom_keys :zoom do
              items :day
            end
            template ~PYRO'<div><button :part="day" type="button">{label}</button></div>'
        ''')

      assert e.message =~ "sends :zoom, which the component does not declare"
    end

    @tag dsl_error: :invalid_zoom_keys
    test "a zoom item that is not a part" do
      e =
        error(~S'''
            prop :zoom, {:enum, [:day, :week]}, default: :day, doc: "The scale."
            event :zoom, detail: [zoom: {:enum, [:day, :week]}], doc: "Zoomed."
            zoom_keys :zoom do
              items :bar
            end
            template ~PYRO'<div><button :part="day" type="button">{label}</button></div>'
        ''')

      assert e.message =~ "names the item :bar, which is not a part of the template"
    end

    @tag dsl_error: :invalid_scroll_range
    test "a range without its event" do
      e =
        error(~S'''
            scroll_range :range do
              on :scroll
            end
            template ~PYRO'<div><div :part="scroll" data-start="2026-11-01" data-px="16">{label}</div></div>'
        ''')

      assert e.message =~ "sends :range, which the component does not declare"
    end

    @tag dsl_error: :invalid_scroll_range
    test "a range on a part without data-px" do
      e =
        error(~S'''
            event :range, detail: [start: :string, end: :string], doc: "The days."
            scroll_range :range do
              on :scroll
            end
            template ~PYRO'<div><div :part="scroll" data-start="2026-11-01">{label}</div></div>'
        ''')

      assert e.message =~ "reads `data-px` of the part :scroll, which does not set it"
    end
  end

  describe "popover and disclosure" do
    @tag dsl_error: :invalid_popover
    test "a popover on a part without the popover attribute" do
      e =
        error(~S'''
            popover on: :panel
            template ~PYRO'<div><div :part="panel">{label}</div></div>'
        ''')

      assert e.message =~ "is `on` :panel, which has no `popover` attribute"
    end

    @tag dsl_error: :invalid_popover
    test "a popover whose open is not a boolean prop" do
      e =
        error(~S'''
            prop :shown, :string, doc: "Shown."
            popover on: :panel, open: :shown
            template ~PYRO'<div><div :part="panel" popover="auto">{label}</div></div>'
        ''')

      assert e.message =~ "reads `open` from :shown, which is not a boolean prop"
    end

    @tag dsl_error: :invalid_disclosure
    test "a disclosure on a part that is not a details" do
      e =
        error(~S'''
            prop :open, :boolean, default: false, doc: "Open."
            disclosure on: :panel
            template ~PYRO'<div><div :part="panel">{label}</div></div>'
        ''')

      assert e.message =~ "only a `<details>` is a disclosure"
    end

    @tag dsl_error: :invalid_disclosure
    test "a disclosure whose toggle event has no open detail" do
      e =
        error(~S'''
            prop :open, :boolean, default: false, doc: "Open."
            event :toggle, doc: "Toggled."
            disclosure on: :details, toggle: :toggle
            template ~PYRO'<div><details :part="details" open={open}><summary>{label}</summary></details></div>'
        ''')

      assert e.message =~
               "sends :toggle, which the component does not declare with the detail `[open: :boolean]`"
    end
  end

  describe "fragment args" do
    test "a call passes each arg, of its type, and no other" do
      e =
        error(~S'''
            fragment :row, ~PYRO"<li>{item}</li>", args: [item: :string]
            template ~PYRO"<ul><.row /></ul>"
        ''')

      assert e.message =~ "`<.row />` needs `item={...}`"

      e =
        error(~S'''
            fragment :row, ~PYRO"<li>{item}</li>", args: [item: :string]
            template ~PYRO"<ul><.row item=\"a\" other=\"b\" /></ul>"
        ''')

      assert e.message =~ "`<.row />` has no arg `other`"

      e =
        error(~S'''
            fragment :row, ~PYRO"<li>{item}</li>", args: [item: :string]
            template ~PYRO"<ul><.row item={1 == 1} /></ul>"
        ''')

      assert e.message =~ "`item={1 == 1}` is boolean"
    end

    test "an arg is not named like a prop or `id`" do
      e =
        error(~S'''
            fragment :row, ~PYRO"<li>{label}</li>", args: [label: :string]
            template ~PYRO"<ul><.row label=\"a\" /></ul>"
        ''')

      assert e.message =~ "has the arg :label, which is also the name of a prop"
    end
  end

  describe "loop variables" do
    test "are not named like a local of the Solid output" do
      e =
        error(~S'''
            prop :items, {:list, :string}, required?: true, doc: "The items."
            template ~PYRO"<ul><li :for={pyro_item <- items}>{pyro_item}</li></ul>"
        ''')

      assert e.message =~ "`pyro_item` is a name of the generated Solid code"

      e =
        error(~S'''
            prop :items, {:list, :string}, required?: true, doc: "The items."
            template ~PYRO"<ul><li :for={global_this <- items}>{global_this}</li></ul>"
        ''')

      assert e.message =~ "`global_this` is a name of the generated Solid code"
    end

    test "are not a reserved word of JavaScript" do
      e =
        error(~S'''
            prop :items, {:list, :string}, required?: true, doc: "The items."
            template ~PYRO"<ul><li :for={class <- items}>{class}</li></ul>"
        ''')

      assert e.message =~
               "`class` is a reserved word of JavaScript; give the variable another name."

      e =
        error(~S'''
            prop :items, {:list, :string}, required?: true, doc: "The items."
            template ~PYRO"<div><p :if={Enum.any?(items, fn default -> default == \"a\" end)}>a</p></div>"
        ''')

      assert e.message =~ "`default` is a reserved word of JavaScript"

      e =
        error(~S'''
            prop :items, {:list, :string}, required?: true, doc: "The items."
            template ~PYRO"<ul><li :for={{new, i} <- Enum.with_index(items)}>{new} {i}</li></ul>"
        ''')

      assert e.message =~ "`new` is a reserved word of JavaScript"
    end

    test "may be named like a function that the Solid output imports" do
      # The runtime's functions are imported under a `pyro` alias
      # (`untrack as pyroUntrack`), so these hide none of them.
      assert %Pyro.IR.Component{} =
               ir(~S'''
                   prop :items, {:list, :string}, required?: true, doc: "The items."
                   template ~PYRO"<ul><li :for={untrack <- items}><b :if={Enum.any?(items, fn zoned_value -> zoned_value == untrack end)}>{untrack}</b></li></ul>"
               ''')
    end
  end

  describe "keyed lists" do
    test "a key goes with a :for over a list" do
      e =
        error(~S"""
            prop :id, :string, required?: true, doc: "The id."
            template ~PYRO"<div :key={id}>x</div>"
        """)

      assert e.message =~ "`:key` goes with `:for`"

      e =
        error(~S"""
            template ~PYRO"<ul><li :for={i <- 1..3} :key={i}>x</li></ul>"
        """)

      assert e.message =~ "a range's items are its integers"
    end

    test "a key is a string, an id or an integer" do
      e =
        error(~S"""
            prop :items, {:list, {:map, [id: {:optional, :string}]}}, required?: true, doc: "The items."
            template ~PYRO"<ul><li :for={item <- items} :key={item.id}>x</li></ul>"
        """)

      assert e.message =~ "a key is a string, an id or an integer that is never nil"
    end

    test "a slot entry takes no key" do
      e =
        error(~S"""
            template ~PYRO"<div><Pyro.Exemplars.Slots><:footer :key={1}>x</:footer></Pyro.Exemplars.Slots></div>"
        """)

      assert e.message =~ "A slot entry cannot take `:key`"
    end
  end

  test "String.to_integer reads only target_value()" do
    e =
      error(~S'''
          prop :count, :string, required?: true, doc: "A count."
          template ~PYRO"<p>{String.to_integer(count)}</p>"
      ''')

    assert e.message =~ "String.to_integer/1 reads only `target_value()`, in an event's detail"
  end

  describe "ids in loops" do
    @tag dsl_error: :loop_id
    test "a nested component's id inside a :for reads the loop variable" do
      e =
        error(~S'''
            prop :items, {:list, {:map, [id: :string]}}, required?: true, doc: "The items."
            template ~PYRO"""
            <ul>
              <li :for={item <- items} :key={item.id}>
                <Pyro.Exemplars.Leaf :part="leaf" id={id_of(:leaf)} text={item.id} />
              </li>
            </ul>
            """
        ''')

      assert e.message =~
               "the `id` of Pyro.Exemplars.Leaf inside a `:for` does not read the loop variable `item`, so every item renders the same id."

      assert e.message =~
               ~s[Fix: add a value of the item that tells it apart: `id={id_of(:leaf) <> "-" <> item.id}`.]

      assert at(e) == {13, 43}
    end

    @tag dsl_error: :loop_id
    test "a fragment that a :for renders reads an arg from the loop in a nested component's id" do
      e =
        error(~S'''
            prop :items, {:list, {:map, [id: :string]}}, required?: true, doc: "The items."
            fragment :row, ~PYRO"""
            <Pyro.Exemplars.Leaf :part="leaf" id={id_of(:leaf)} text={item.id} />
            """, args: [item: {:map, [id: :string]}]
            template ~PYRO"""
            <ul>
              <li :for={item <- items} :key={item.id}><.row item={item} /></li>
            </ul>
            """
        ''')

      assert e.message =~
               "the `id` of Pyro.Exemplars.Leaf in fragment :row, which a `:for` renders, does not read the arg `item` that the call passes from the loop"

      assert e.message =~
               ~s[Fix: add a value of the item that tells it apart: `id={id_of(:leaf) <> "-" <> item.id}`.]

      assert at(e) == {11, 39}
    end

    @tag dsl_error: :loop_id
    test "a fragment that a :for renders without an arg from the loop has no id that tells the items apart" do
      e =
        error(~S'''
            prop :items, {:list, {:map, [id: :string]}}, required?: true, doc: "The items."
            fragment :row, ~PYRO"""
            <Pyro.Exemplars.Leaf :part="leaf" id={id_of(:leaf)} text="x" />
            """
            template ~PYRO"""
            <ul>
              <li :for={item <- items} :key={item.id}><.row /></li>
            </ul>
            """
        ''')

      assert e.message =~ "no arg of the call reads the loop variable `item`"
      assert e.message =~ "`<.row item={item} />`"
    end

    test "a fragment that a :for renders compiles when the id reads the arg" do
      ir(~S'''
          prop :items, {:list, {:map, [id: :string]}}, required?: true, doc: "The items."
          fragment :row, ~PYRO"""
          <Pyro.Exemplars.Leaf :part="leaf" id={id_of(:leaf) <> "-" <> item.id} text={item.id} />
          """, args: [item: {:map, [id: :string]}]
          template ~PYRO"""
          <ul>
            <li :for={item <- items} :key={item.id}><.row item={item} /></li>
          </ul>
          """
      ''')
    end

    test "an id that reads the loop variable or its index compiles" do
      ir(~S'''
          prop :items, {:list, {:map, [id: :string]}}, required?: true, doc: "The items."
          template ~PYRO"""
          <ul>
            <li :for={{item, i} <- Enum.with_index(items)} :key={item.id}>
              <Pyro.Exemplars.Leaf :part="leaf" id={id_of(:leaf) <> "-" <> Integer.to_string(i)} text={item.id} />
            </li>
          </ul>
          """
      ''')
    end
  end

  describe "slots with arguments" do
    test "a slot with an argument gets one of its type" do
      e =
        error(~S"""
            slot :item, arg: :string, doc: "An item."
            template ~PYRO"<div><:slot name=\"item\" /></div>"
        """)

      assert e.message =~ ~s|gets a value (string)|

      e =
        error(~S"""
            slot :item, arg: :string, doc: "An item."
            template ~PYRO"<div><:slot name=\"item\" arg={1} /></div>"
        """)

      assert e.message =~ "but the slot :item gets string"
    end

    test "a slot without an argument gets none" do
      e =
        error(~S"""
            slot :item, doc: "An item."
            template ~PYRO"<div><:slot name=\"item\" arg={1} /></div>"
        """)

      assert e.message =~ "The slot :item gets no value"
    end

    test "a helper takes maps of known fields, not open maps" do
      e =
        error(~S"""
            helper :ids do
              arg :items, {:list, {:map, [id: :string], open: true}}
              returns {:list, :string}
              doc "The ids."
              body(do: Enum.map(items, fn i -> i.id end))
            end

            template ~PYRO"<div>x</div>"
        """)

      assert e.message =~ "takes an open map"
    end

    test "a slot with entries renders one entry, and only such a slot takes one" do
      e =
        error(~S"""
            slot :col, entry: [id: :string], doc: "A column."
            template ~PYRO"<div><span :for={c <- col}><:slot name=\"col\" /></span></div>"
        """)

      assert e.message =~ ~s|The slot :col has entries: render one with|

      e =
        error(~S"""
            slot :col, doc: "A column."
            template ~PYRO"<div><:slot name=\"col\" entry={1} /></div>"
        """)

      assert e.message =~ "The slot :col has no entries"

      e =
        error(~S"""
            slot :col, entry: [id: :string], doc: "A column."
            template ~PYRO"<div><:slot name=\"col\" entry={1} /></div>"
        """)

      assert e.message =~ "but an entry of the slot :col is"
    end

    test "a component has one open map, and a story reads only a slot's argument" do
      e =
        error(~S"""
            prop :a, {:list, {:map, [id: :string], open: true}}, required?: true, doc: "A."
            prop :b, {:list, {:map, [label: :string], open: true}}, required?: true, doc: "B."
            template ~PYRO"<div>x</div>"
        """)

      assert e.message =~ "the component has 2 different open maps"

      e =
        error(~S"""
            slot :note, doc: "A note."
            template ~PYRO"<div><:slot name=\"note\" /></div>"

            stories do
              story :default do
                slots note: [{:arg, :label}]
              end
            end
        """)

      assert e.message =~ "reads `{:arg, ...}` in the slot :note, which gets no value"
    end

    test ":let names the argument of a slot that has one" do
      e =
        error(~S"""
            template ~PYRO"<div><Pyro.Exemplars.Slots><:footer :let={x}>x</:footer></Pyro.Exemplars.Slots></div>"
        """)

      assert e.message =~ "the slot :footer of Pyro.Exemplars.Slots gets no value"

      e =
        error(~S"""
            template ~PYRO"<div :let={x}>x</div>"
        """)

      assert e.message =~ "`:let` goes on a slot entry"
    end
  end

  describe "reorder" do
    # A list that reorders, with a controller that runs the generated
    # modules (the sortable exemplar's).
    @move ~S'''
        event :move,
          detail: [id: :string, target: {:optional, :string}, position: {:enum, [:before, :after, :last]}],
          doc: "Moved."

        event :pick_up, detail: [id: :string], doc: "Picked up."
        event :put_down, detail: [id: :string], doc: "Put down."
        controller "test/support/exemplars/sortable.ts", emits: [:move, :pick_up, :put_down]
    '''

    @list ~S'''
        template ~PYRO"""
        <div>
          <span :part="status" role="status"></span>
          <span :part="note"></span>
          <ul><li :part="item"><span :part="grip"></span><button :part="handle">=</button></li></ul>
        </div>
        """
    '''

    test "takes a name and a block, with presence and drag on a part" do
      ir =
        ir(
          @move <>
            ~S'''
                prop :presence, :boolean, default: false, doc: "Shared."
                prop :moving, {:list, {:map, [id: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}}, default: [], doc: "Moving."
                prop :moving_label, :string, doc: "The text beside the initials."

                reorder :items do
                  items :item
                  handle :handle
                  emit :move
                  drag :grip
                  status :status

                  presence :presence do
                    moving :moving
                    pick_up :pick_up
                    put_down :put_down
                    label :moving_label
                  end
                end
            ''' <> @list
        )

      assert [%{name: :items, presence: %{prop: :presence, label: :moving_label}}] =
               ir.reorder.reorders

      assert ir.reorder.source =~ ~s("drag":"[data-part~=\\"grip\\"]")
      assert :presence in ir.controller.props
    end

    @tag dsl_error: :invalid_reorder
    test "the keyword form shows the new one" do
      e = error(@move <> "    reorder items: :item, handle: :handle, emit: :move\n" <> @list)
      assert e.message =~ "`reorder` takes a name and a block now"
      assert e.message =~ "reorder :items do"
    end

    @tag dsl_error: :invalid_reorder
    test "needs items, a handle and an event" do
      e =
        error(
          @move <>
            "    reorder :items do\n      items :item\n      handle :handle\n    end\n" <> @list
        )

      assert e.message =~ "`reorder :items` needs `emit`"
    end

    @tag dsl_error: :invalid_reorder
    test "names parts of the template" do
      e =
        error(
          @move <>
            "    reorder :items do\n      items :row\n      handle :handle\n      emit :move\n    end\n" <>
            @list
        )

      assert e.message =~
               "`reorder :items` names :row as `items`, which is not a part of the template"

      e =
        error(
          @move <>
            "    reorder :items do\n      items :item\n      handle :handle\n      emit :move\n      drag :head\n    end\n" <>
            @list
        )

      assert e.message =~ "takes `drag :handle`, `drag :item` or a part of the item"

      e =
        error(
          @move <>
            "    reorder :items do\n      items :item\n      handle :handle\n      emit :move\n      status :note\n    end\n" <>
            @list
        )

      assert e.message =~ "status :note has no `role=\"status\"`"
    end

    @tag dsl_error: :invalid_reorder
    test "sends its event with the detail, from the controller" do
      e =
        error(
          ~S'''
              event :move, detail: [id: :string], doc: "Moved."
              controller "test/support/exemplars/sortable.ts", emits: [:move]
              reorder :items do
                items :item
                handle :handle
                emit :move
              end
          ''' <> @list
        )

      assert e.message =~ "`reorder :items` sends :move with the detail `{id, target, position}`"

      e =
        error(
          ~S'''
              event :move,
                detail: [id: :string, target: {:optional, :string}, position: {:enum, [:before, :after, :last]}],
                doc: "Moved."

              reorder :items do
                items :item
                handle :handle
                emit :move
              end
          ''' <> @list
        )

      assert e.message =~ "`reorder :items` runs in the controller, and the component has none"

      e =
        error(
          ~S'''
              event :move,
                detail: [id: :string, target: {:optional, :string}, position: {:enum, [:before, :after, :last]}],
                doc: "Moved."

              controller "test/support/exemplars/sortable.ts"
              reorder :items do
                items :item
                handle :handle
                emit :move
              end
          ''' <> @list
        )

      assert e.message =~ "whose `emits:` does not list it"
    end

    @tag dsl_error: :invalid_reorder
    test "a presence names a boolean prop, typed props and events" do
      reorder = fn presence ->
        "    reorder :items do\n      items :item\n      handle :handle\n      emit :move\n" <>
          presence <> "    end\n"
      end

      e =
        error(
          @move <>
            ~S'''
                prop :shared, :string, doc: "Shared."
            ''' <>
            reorder.(
              "      presence :shared do\n        moving :label\n        pick_up :pick_up\n        put_down :put_down\n      end\n"
            ) <> @list
        )

      assert e.message =~ "turned on by :shared, which is not a boolean prop"

      e =
        error(
          @move <>
            ~S'''
                prop :presence, :boolean, default: false, doc: "Shared."
            ''' <>
            reorder.(
              "      presence :presence do\n        moving :label\n        pick_up :pick_up\n        put_down :put_down\n      end\n"
            ) <> @list
        )

      assert e.message =~ "reads :label as `moving`, which is not a prop of type"

      e =
        error(
          ~S'''
              event :move,
                detail: [id: :string, target: {:optional, :string}, position: {:enum, [:before, :after, :last]}],
                doc: "Moved."

              event :pick_up, detail: [card: :string], doc: "Picked up."
              event :put_down, detail: [id: :string], doc: "Put down."
              controller "test/support/exemplars/sortable.ts", emits: [:move, :pick_up, :put_down]
              prop :presence, :boolean, default: false, doc: "Shared."
              prop :moving, {:list, {:map, [id: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}}, default: [], doc: "Moving."
          ''' <>
            reorder.(
              "      presence :presence do\n        moving :moving\n        pick_up :pick_up\n        put_down :put_down\n      end\n"
            ) <> @list
        )

      assert e.message =~ "sends :pick_up with the detail `{id}`, but the event declares `{card}`"

      e =
        error(
          @move <>
            ~S'''
                prop :presence, :boolean, default: false, doc: "Shared."
                prop :moving, {:list, {:map, [id: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}}, default: [], doc: "Moving."
            ''' <>
            reorder.(
              "      presence :presence do\n        move :move\n        moving :moving\n        pick_up :pick_up\n        put_down :put_down\n      end\n"
            ) <> @list
        )

      assert e.message =~ "names `move`, but a reorder's items move by its `emit`"
    end

    @tag dsl_error: :invalid_reorder
    test "a presence's label is a string prop" do
      presence = fn label ->
        @move <>
          ~S'''
              prop :presence, :boolean, default: false, doc: "Shared."
              prop :moving, {:list, {:map, [id: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}}, default: [], doc: "Moving."
              prop :count, :integer, default: 0, doc: "A count."
          ''' <>
          "    reorder :items do\n      items :item\n      handle :handle\n      emit :move\n" <>
          "      presence :presence do\n        moving :moving\n        pick_up :pick_up\n        put_down :put_down\n        label #{label}\n      end\n    end\n" <>
          @list
      end

      e = error(presence.(":count"))
      assert e.message =~ "shows :count as `label`, which is not a string prop"

      e = error(presence.(":nothing"))
      assert e.message =~ "shows :nothing as `label`, which is not a string prop"
    end
  end

  describe "motion" do
    @items ~S'''
        controller "test/support/exemplars/sortable.ts"
        prop :moved, {:list, {:map, [id: :string, at: :integer]}}, default: [], doc: "Moved."
        template ~PYRO"""
        <div><ul :part="list"><li :part="item">x</li></ul></div>
        """
    '''

    test "a bare slide takes the defaults" do
      ir =
        ir(
          "    motion :items do\n      items :item\n      within :list\n      lift :raise\n      slide\n    end\n" <>
            @items
        )

      assert [%{slide: %{duration: :base, easing: :standard}, lift: :raise, within: :list}] =
               ir.motion.motions

      assert ir.motion.source =~ "motionUpdate"
    end

    test "the private properties read the public motion tokens, then the DSL's choice" do
      ir =
        ir(
          "    motion :items do\n      items :item\n      slide\n      flash do\n        moved :moved\n        color :danger\n        duration :fast\n      end\n    end\n" <>
            @items
        )

      values =
        for rule <- ir.style.rules,
            decl <- rule.declarations,
            into: %{},
            do: {decl.property, decl.value}

      assert values["--_motion-slide-duration"] ==
               "var(--pyro-motion-slide-duration, var(--pyro-duration-base))"

      assert values["--_motion-slide-easing"] ==
               "var(--pyro-motion-slide-easing, var(--pyro-easing-standard))"

      assert values["--_motion-flash"] ==
               "var(--pyro-motion-flash, var(--pyro-color-danger-accent))"

      assert values["--_motion-flash-duration"] ==
               "var(--pyro-motion-flash-duration, var(--pyro-duration-fast))"
    end

    @tag dsl_error: :css_unknown_token
    test "--motion() names a motion token" do
      e =
        error(~S'''
            template ~PYRO"<div>x</div>"
            style ~CSS"""
            :host {
              --_glow: --motion(glow, --color(neutral, accent));
            }
            """
        ''')

      assert e.message =~ "`--motion(glow)` is not a motion token"
    end

    @tag dsl_error: :invalid_motion
    test "names parts and a lift" do
      e = error("    motion :items do\n      items :row\n    end\n" <> @items)

      assert e.message =~
               "`motion :items` names :row as `items`, which is not a part of the template"

      e = error("    motion :items do\n      items :item\n      within :box\n    end\n" <> @items)
      assert e.message =~ "measures `within` :box, which is not a part"

      e = error("    motion :items do\n      items :item\n      lift :spin\n    end\n" <> @items)
      assert e.message =~ "takes `lift :tilt`, `:raise` or `:none`, not :spin"
    end

    @tag dsl_error: :invalid_motion
    test "takes the design's durations, easings and colors" do
      e =
        error(
          "    motion :items do\n      items :item\n      slide do\n        duration :glacial\n      end\n    end\n" <>
            @items
        )

      assert e.message =~ "`duration :glacial` is not a duration of the design (:fast, :base)"

      e =
        error(
          "    motion :items do\n      items :item\n      slide do\n        easing :bouncy\n      end\n    end\n" <>
            @items
        )

      assert e.message =~ "`easing :bouncy` is not an easing of the design"

      e =
        error(
          "    motion :items do\n      items :item\n      flash do\n        moved :moved\n        duration :base\n      end\n    end\n" <>
            @items
        )

      assert e.message =~ "`flash` color :info is not a color role of the design"
    end

    @tag dsl_error: :invalid_motion
    test "a flash reads a moved prop" do
      e =
        error(
          "    motion :items do\n      items :item\n      flash do\n        moved :label\n        duration :base\n        color :primary\n      end\n    end\n" <>
            @items
        )

      assert e.message =~ "reads :label as `moved`, which is not a prop of type"
    end

    @tag dsl_error: :invalid_motion
    test "one motion for the items, beside a controller that does not run it" do
      e =
        error(
          "    motion :a do\n      items :item\n    end\n    motion :b do\n      items :item\n    end\n" <>
            @items
        )

      assert e.message =~ "two motions are over the items :item"

      e =
        error(~S'''
            motion :items do
              items :item
            end
            controller "test/support/motion_glue.ts"
            template ~PYRO"<ul><li :part=\"item\">x</li></ul>"
        ''')

      assert e.message =~
               "test/support/motion_glue.ts calls `motionMount`, which the generated code calls itself"
    end
  end

  describe "read_only, picker and indeterminate" do
    @box ~S'''
        template ~PYRO"<div><input :part=\"box\" type=\"checkbox\" aria-label=\"x\" /></div>"
    '''

    @tag dsl_error: :invalid_guard
    test "read_only names a boolean prop" do
      e = error("    read_only :label\n" <> @box)
      assert e.message =~ "`read_only` names :label, a prop of type :string, not a boolean."

      e = error("    read_only :locked\n" <> @box)
      assert e.message =~ "`read_only` names :locked, which is not a prop."
    end

    @tag dsl_error: :invalid_guard
    test "read_only guards controls with parts that do not bind the guarded event" do
      e =
        error(~S'''
            prop :ro, :boolean, default: false, doc: "Read-only."
            read_only :ro
            template ~PYRO"<div><input type=\"text\" aria-label=\"x\" /></div>"
        ''')

      assert e.message =~ "and it has none"

      e =
        error(~S'''
            prop :ro, :boolean, default: false, doc: "Read-only."
            read_only :ro
            template ~PYRO"<div><select aria-label=\"x\"><option>a</option></select></div>"
        ''')

      assert e.message =~ "guards a `<select>` without a `:part`"

      e =
        error(~S'''
            prop :ro, :boolean, default: false, doc: "Read-only."
            event :toggle, doc: "Toggled."
            read_only :ro
            template ~PYRO"<div><input :part=\"box\" type=\"checkbox\" aria-label=\"x\" :on-click={emit(:toggle)} /></div>"
        ''')

      assert e.message =~ "guards the `click` of the part :box, which binds it itself"
    end

    @tag dsl_error: :invalid_guard
    test "picker names a button part that does not bind click" do
      e = error("    picker :open\n" <> @box)
      assert e.message =~ "`picker` names :open, which is not a part of the template."

      e = error("    picker :box\n" <> @box)
      assert e.message =~ "`picker` names :box, which is not a `<button>`."

      e =
        error(~S'''
            event :open, doc: "Opened."
            picker :open
            template ~PYRO"<div><button :part=\"open\" type=\"button\" :on-click={emit(:open)}>o</button></div>"
        ''')

      assert e.message =~ "`picker` takes the `click` of the part :open, which binds it itself"
    end

    @tag dsl_error: :template_type
    test "indeterminate is a boolean property of an input with a part" do
      e =
        error(~S'''
            prop :mixed, :boolean, default: false, doc: "Mixed."
            template ~PYRO"<div><input type=\"checkbox\" aria-label=\"x\" indeterminate={mixed} /></div>"
        ''')

      assert e.message =~ "`indeterminate` is a property of an `<input>` with a `:part`"

      e =
        error(~S'''
            template ~PYRO"<div><input :part=\"box\" type=\"checkbox\" aria-label=\"x\" indeterminate={label} /></div>"
        ''')

      assert e.message =~ "a boolean"
    end
  end

  describe "localization" do
    @tag dsl_error: :duplicate_message
    test "two messages of a component have the same text" do
      e =
        error(~S'''
            messages do
              message :close, "Close", doc: "Closes."
              message :dismiss, "Close", doc: "Dismisses."
            end

            template ~PYRO"<div>{msg(:close)} {msg(:dismiss)}</div>"
        ''')

      assert e.message =~ "the messages `close` and `dismiss` have the same text, \"Close\""
      assert e.message =~ "one translation"
    end

    @tag dsl_error: :template_type
    test "format checks its kind, values and options at compile time" do
      at = fn expr ->
        error("""
            prop :at, :string, required?: true, doc: "An ISO date."
            prop :n, :integer, required?: true, doc: "A count."
            template ~PYRO"<div>{#{expr}}</div>"
        """).message
      end

      assert at.("format(at, :day)") =~ "`format/3` has no kind :day."
      assert at.("format(label, :number)") =~ "`format(..., :number)` takes integer or float"
      assert at.("format(at, :date_range)") =~ "takes two values"

      assert at.("format(at, :date, style: :huge)") =~
               "`style:` of `format(..., :date)` is one of"

      assert at.("format(at, :date, colour: :red)") =~ "has no option `colour:`"
      assert at.("format(n, :currency)") =~ "`format(..., :currency)` needs `currency:`."

      assert at.("format(at, :date, style: :long, month: :long)") =~
               "takes a style or fields, not both"

      assert at.("format(n, :number, min_fraction: 3, max_fraction: 1)") =~
               "`min_fraction:` is more than `max_fraction:`."

      assert at.("format_date(at, :date)") =~ "`format_date` is gone: use"
    end

    @tag dsl_error: :template_type
    test "format is not for a native date or time input" do
      e =
        error(~S'''
            prop :at, :string, required?: true, doc: "An ISO date."
            template ~PYRO"<div><input type=\"date\" aria-label=\"d\" value={format(at, :date)} /></div>"
        ''')

      assert e.message =~ "`format/3` is for displays"
    end

    @tag dsl_error: :invalid_zoned
    test "zoned names a hidden input, a datetime-local control and string props" do
      zoned = fn options, template ->
        error("""
            prop :value, :string, doc: "The value."
            prop :count, :integer, doc: "A count."
            event :input, detail: [value: :string], doc: "Edited."
            event :pick, doc: "Picked."

            zoned :canonical do
        #{options}
            end

            template ~PYRO"#{template}"
        """).message
      end

      ok =
        ~S|<div><input :part=\"control\" id={id_of(:control)} type=\"datetime-local\" aria-label=\"t\" /><input :part=\"canonical\" type=\"hidden\" value={value} /></div>|

      assert zoned.(
               "      value :value\n      control :control",
               ~S|<div><input :part=\"control\" id={id_of(:control)} type=\"datetime-local\" aria-label=\"t\" /><input :part=\"canonical\" type=\"text\" aria-label=\"v\" /></div>|
             ) =~
               "which is not an `<input type=\"hidden\">`"

      assert zoned.(
               "      value :value\n      control :control",
               ~S|<div><input :part=\"control\" id={id_of(:control)} type=\"date\" aria-label=\"t\" /><input :part=\"canonical\" type=\"hidden\" /></div>|
             ) =~
               "is not an `<input type=\"datetime-local\">`"

      assert zoned.(
               "      value :value\n      control :control",
               ~S|<div><input :part=\"control\" id={id_of(:control)} type=\"datetime-local\" aria-label=\"t\" value={value} /><input :part=\"canonical\" type=\"hidden\" /></div>|
             ) =~
               "sets `value`, which the hidden input :canonical carries"

      assert zoned.("      value :count\n      control :control", ok) =~
               "`value` names :count, which is not a string prop"

      assert zoned.("      value :value\n      control :control\n      emit :pick", ok) =~
               "sends `:input` and `:change`, not :pick"

      assert zoned.("      value :value\n      control :control\n      emit :change", ok) =~
               "sends :change, which the component does not declare"
    end
  end

  defp collection_error(options, template) do
    error("""
        collection :rows do
          doc "The rows."
    #{options}
        end

        template ~PYRO\"\"\"
        #{template}
        \"\"\"
    """).message
  end

  describe "collection" do
    @tag dsl_error: :invalid_collection
    test "is keyed by a field of its shape" do
      assert collection_error(
               "        shape label: :string",
               ~S|<div><ul :part="rows"><li :for={r <- rows} :key={r.label}>{r.label}</li></ul></div>|
             ) =~
               "is keyed by :id, which is not a string, id or integer field of its shape"
    end

    @tag dsl_error: :invalid_collection
    test "renders in a `:for` keyed by its key" do
      shape = "        shape id: :string, label: :string"

      assert collection_error(
               shape,
               ~S|<div><ul :part="rows"><li :for={r <- rows}>{r.label}</li></ul></div>|
             ) =~ "the `:for` over collection :rows is not keyed by its key :id"

      assert collection_error(shape, ~S|<div>{label}</div>|) =~
               "the template does not render collection :rows with a `:for`"
    end

    @tag dsl_error: :invalid_collection
    test "that a stream may hold renders once, as an element in a part of its own" do
      shape = "        shape id: :string, label: :string"
      item = ~S|<li :for={r <- rows} :key={r.id}>{r.label}</li>|

      assert collection_error(shape, "<div><ul>#{item}</ul></div>") =~
               "is not in an element with a `:part`"

      assert collection_error(shape, ~s(<div><ul :part="rows"><li>First</li>#{item}</ul></div>)) =~
               "has other children, which a stream would remove"

      assert collection_error(
               shape,
               ~s(<div><ul :part="rows">#{item}</ul><ol :part="again">#{item}</ol></div>)
             ) =~
               "renders in more than one `:for`"

      assert collection_error(
               shape,
               ~S|<div data-count={Enum.count(rows)}><ul :part="rows"><li :for={r <- rows} :key={r.id}>{r.label}</li></ul></div>|
             ) =~ "reads collection :rows outside its `:for`"
    end

    test "that is whole is read in full" do
      ok =
        try do
          collection_error(
            "        shape id: :string, label: :string\n        whole true",
            ~S|<div data-count={Enum.count(rows)}><span :for={r <- rows} :key={r.id}>{r.label}</span></div>|
          )
        rescue
          ExUnit.AssertionError -> :compiled
        end

      assert ok == :compiled
    end
  end
end
