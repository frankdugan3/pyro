defmodule Pyro.ExprFunctionTest.Plato do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :plato,
    args: [gravity: :float],
    returns: :float,
    doc: "Degrees Plato of a specific gravity."

  examples [{[1.050], 12.39}, {[1.0], 0.0}]

  def elixir(g), do: -616.868 + 1111.14 * g - 630.272 * g * g + 135.997 * g * g * g

  def typescript,
    do: ~S"""
    (g: number): number => -616.868 + 1111.14 * g - 630.272 * g * g + 135.997 * g * g * g
    """
end

defmodule Pyro.ExprFunctionTest.OtherPlato do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :plato,
    args: [gravity: :float],
    returns: :float,
    doc: "Another."

  def elixir(g), do: g
  def typescript, do: "(g: number): number => g"
end

defmodule Pyro.ExprFunctionTest.MyJoin do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :join,
    args: [a: :string],
    returns: :string,
    doc: "A join."

  def elixir(a), do: a
  def typescript, do: "(a: string): string => a"
end

defmodule Pyro.ExprFunctionTest.Shown do
  @moduledoc false
  # A function with a typed argument: the kind of its value, from its type.
  use Pyro.Expr.Function,
    name: :shown,
    args: [value: {:var, :t}],
    typed_args: [kind: :string, names: {:list, :string}],
    returns: :string,
    doc: "The value as text."

  examples [{[true, "boolean", []], "yes"}, {["a", "other", ["x"]], "a"}]

  def typed_args([value]) do
    case Pyro.Template.Types.type_of(value) do
      :boolean -> ["boolean", []]
      _ -> ["other", [:a, "b"]]
    end
  end

  def elixir(value, "boolean", _names), do: if(value, do: "yes", else: "no")
  def elixir(value, _kind, _names), do: to_string(value)

  def typescript,
    do: ~S"""
    (value: unknown, kind: string, _names: string[]): string => kind === "boolean" ? (value ? "yes" : "no") : String(value)
    """
end

defmodule Pyro.ExprFunctionTest.Expr do
  @moduledoc false
  # A library's functions, listed once (`functions: Pyro.ExprFunctionTest.Expr`).
  def functions, do: [Pyro.ExprFunctionTest.Plato]
end

defmodule Pyro.ExprFunctionTest.MoreExpr do
  @moduledoc false
  # A list that names another list and repeats a function.
  def functions, do: [Pyro.ExprFunctionTest.Expr, Pyro.ExprFunctionTest.Plato]
end

defmodule Pyro.ExprFunctionTest.Library do
  @moduledoc false
  use Pyro.Library,
    design: "../../support/design.json",
    components: [],
    functions: Pyro.ExprFunctionTest.Expr

  description "A library with a functions module."
  guide "A test library."
end

defmodule Pyro.ExprFunctionTest.UI do
  @moduledoc false
  use Pyro.App,
    libraries: [Pyro.TestApp.Library],
    design: "../../support/app/design.json",
    functions: Pyro.ExprFunctionTest.Expr
end

defmodule Pyro.ExprFunctionTest.AppGravity do
  @moduledoc false
  use Pyro.ExprFunctionTest.UI, :component

  component :app_gravity do
    prop :gravity, :float, required?: true
    template ~PYRO"<span>{format(plato(gravity), :number)}</span>"
  end
end

defmodule Pyro.ExprFunctionTest do
  # `Pyro.Expr.Function`: the built-ins' and a custom function's examples
  # on Elixir and on the copy that a LiveView package gets, the checks of
  # `use Pyro.Expr.Function`, and registering one with a component.
  # (TypeScript: pyro_solid's `Pyro.Emitter.SolidFunctionsTest`.)
  use ExUnit.Case, async: true

  alias Pyro.Expr.Function
  alias Pyro.Expr.Functions
  alias Pyro.ExprFunctionTest.Plato

  @design Path.expand("../../support/design.json", __DIR__)

  setup {Pyro.Test.DslError, :expect_tagged_code}

  test "every built-in gives the results of its examples, also as a package's copy" do
    for module <- Functions.list() do
      spec = Function.spec(module)
      assert spec.examples != [], "#{inspect(module)} has no examples"
      assert spec.elixir_source, "#{inspect(module)}: no source to copy"
      assert Function.failures(module) == [], inspect(module)
    end
  end

  test "a custom function's examples run on Elixir and on its copy" do
    assert Function.failures(Plato) == []
    assert Function.spec(Plato).elixir_source =~ "def elixir(g)"
    refute Function.spec(Plato).elixir_source =~ "typescript"
    refute Function.spec(Plato).elixir_source =~ "examples"
  end

  test "names in TypeScript and in a LiveView package" do
    spec = Function.spec(Functions.StartsWith)
    assert Function.ts_name(spec) == "startsWith"
    assert Function.module_name(spec) == "StartsWith"
  end

  describe "use Pyro.Expr.Function" do
    defp compile(source) do
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        send(self(), {:result, try_compile(source)})
      end)

      receive do
        {:result, result} -> result
      end
    end

    defp try_compile(source) do
      Code.compile_string(source, "function_test.ex")
      flunk("expected a compile error")
    rescue
      e in CompileError -> e
    end

    defp function(opts, body \\ "def elixir(a), do: a\ndef typescript, do: \"(a: string) => a\"") do
      compile("""
      defmodule Pyro.ExprFunctionTest.F#{System.unique_integer([:positive])} do
        use Pyro.Expr.Function, #{opts}
        #{body}
      end
      """)
    end

    test "checks the name, the types, the docs and the implementations" do
      assert function(~s|name: :Bad, args: [a: :string], returns: :string, doc: "D."|).description =~
               "snake_case"

      assert function(~s|name: :format, args: [a: :string], returns: :string, doc: "D."|).description =~
               "is a form of Expr"

      assert function(~s|name: :f, args: [a: :text], returns: :string, doc: "D."|).description =~
               "the type of the argument `a` is :text"

      assert function(~s|name: :f, args: [a: :string], returns: {:var, :t}, doc: "D."|).description =~
               "no argument binds"

      assert function(~s|name: :f, args: [a: :string], returns: :string|).description =~
               "`doc:`"

      assert function(~s|name: :f, args: [a: :string], returns: :string, doc: "D."|, "").description =~
               "no `def elixir/1`"

      assert function(
               ~s|name: :f, args: [a: :string], returns: :string, doc: "D."|,
               "def elixir(a), do: a\ndef typescript, do: \"\"\nexamples [{[], 1}]"
             ).description =~ "each with 1 arguments"
    end
  end

  describe "a component's functions" do
    defp component(opts, body) do
      Code.compile_string("""
      defmodule Pyro.ExprFunctionTest.C#{System.unique_integer([:positive])} do
        use Pyro.Component, design: #{inspect(@design)}#{opts}

        component :c do
          description "C."
          guide "C."
      #{body}
        end
      end
      """)
      |> List.last()
      |> elem(0)
      |> Pyro.Component.Info.ir()
    end

    defp component_error(opts, body) do
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        result =
          try do
            component(opts, body)
            flunk("expected a DSL error")
          rescue
            e in Spark.Error.DslError -> Pyro.Test.DslError.assert_tagged_code(e)
          end

        send(self(), {:result, result})
      end)

      receive do
        {:result, result} -> result
      end
    end

    test "a functions module stands for its list" do
      c =
        component(", functions: Pyro.ExprFunctionTest.Expr", ~S"""
            prop :gravity, :float, required?: true, doc: "A gravity."
            template ~PYRO"<span>{format(plato(gravity), :number)}</span>"
        """)

      assert [%Function{name: :plato}] = Functions.used(c)
    end

    test "a list may mix function modules and functions modules" do
      assert Functions.modules(Pyro.ExprFunctionTest.MoreExpr) == [Plato]

      assert Functions.modules([Pyro.ExprFunctionTest.MyJoin, Pyro.ExprFunctionTest.MoreExpr]) ==
               [Pyro.ExprFunctionTest.MyJoin, Plato]

      assert Functions.modules(nil) == []
      assert Functions.modules([String]) == [String]
    end

    test "a library and an app name a functions module" do
      assert Pyro.Library.Info.functions(Pyro.ExprFunctionTest.Library) == [Plato]

      ir = Pyro.Component.Info.ir(Pyro.ExprFunctionTest.AppGravity)
      assert [%Function{name: :plato}] = Functions.used(ir)
    end

    test "a template calls a listed function, typed and lowered" do
      c =
        component(", functions: [Pyro.ExprFunctionTest.Plato]", ~S'''
            prop :gravity, :float, required?: true, doc: "A gravity."
            template ~PYRO"<span>{format(plato(gravity), :number)}</span>"
        ''')

      assert [%Function{name: :plato}] = Functions.used(c)
      assert [{:fun, :float, {:plato, Plato}, _}] = Pyro.Template.Lower.find_all(c, :fun)
    end

    test "typed arguments follow the written ones, from their types" do
      c =
        component(", functions: [Pyro.ExprFunctionTest.Shown]", ~S|
            prop :on, :boolean, default: false, doc: "On."
            prop :name, :string, default: "", doc: "A name."
            template ~PYRO"<span>{shown(on)} {shown(name)}</span>"
        |)

      assert [
               {:fun, :string, {:shown, _},
                [_, {:lit, :string, "boolean"}, {:lit, {:list, nil}, []}]},
               {:fun, :string, {:shown, _},
                [_, {:lit, :string, "other"}, {:list_lit, {:list, :string}, [_, _]}]}
             ] = Pyro.Template.Lower.find_all(c, :fun)

      assert Function.failures(Pyro.ExprFunctionTest.Shown) == []
      refute Function.spec(Pyro.ExprFunctionTest.Shown).elixir_source =~ "typed_args"
    end

    test "a type variable carries the items' type to the result" do
      c =
        component("", ~S'''
            prop :items, {:list, {:map, [id: :string, offset: :integer, span: :integer]}},
              default: [],
              doc: "Items."

            template ~PYRO"""
            <ul><li :for={bar <- pack_lanes(items)} data-lane={bar.lane}>{bar.item.id}</li></ul>
            """
        ''')

      assert [{:fun, {:list, {:map, fields}}, {:pack_lanes, _}, _}] =
               Pyro.Template.Lower.find_all(c, :fun)

      assert fields[:item] == {:map, [id: :string, offset: :integer, span: :integer]}
    end

    @tag dsl_error: :invalid_function
    test "a listed module is a function" do
      e = component_error(", functions: [String]", ~S'    template ~PYRO"<span>x</span>"')
      assert e.message =~ "lists String, which is not a function"
    end

    @tag dsl_error: :invalid_function
    test "a function does not take a built-in's name" do
      e =
        component_error(
          ", functions: [Pyro.ExprFunctionTest.MyJoin]",
          ~S'    template ~PYRO"<span>x</span>"'
        )

      assert e.message =~ "is named `join`, which is a built-in function of Expr"
    end

    @tag dsl_error: :invalid_function
    test "two functions do not have one name" do
      e =
        component_error(
          ", functions: [Pyro.ExprFunctionTest.Plato, Pyro.ExprFunctionTest.OtherPlato]",
          ~S'    template ~PYRO"<span>x</span>"'
        )

      assert e.message =~ "are both named `plato`"
    end
  end
end
