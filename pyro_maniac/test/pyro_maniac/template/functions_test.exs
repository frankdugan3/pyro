defmodule PyroManiac.Template.FunctionsTest do
  # The template functions of the Ash extension
  # (`PyroManiac.Template.Ash.Functions`): `text(value)` typed against the
  # resource's field, `label(:field)`, their examples, and their Solid calls.
  use ExUnit.Case, async: true

  alias PyroManiac.Template.Ash.Functions

  defp compile(template) do
    name = "PyroManiac.Template.FunctionsTest.C#{System.unique_integer([:positive])}"

    [{module, _} | _] =
      Code.compile_string("""
      defmodule #{name} do
        use PyroManiac.Fixtures.UI, :component
        alias PyroManiac.Fixtures.Brew.Batch

        component :functions_probe do
          prop :batch, Batch, required?: true
          prop :on, :boolean, default: false

          template ~PYRO\"\"\"
          #{template}
          \"\"\"
        end
      end
      """)
      |> Enum.reverse()

    module
  end

  defp funs(module),
    do: module |> Pyro.Component.Info.ir() |> Pyro.Template.Lower.find_all(:fun)

  test "the extension brings the functions, and their examples hold" do
    assert PyroManiac.Template.Ash.functions() == Functions.functions()

    for f <- Functions.functions() do
      assert Pyro.Expr.Function.failures(f) == [], inspect(f)
    end
  end

  test "`text` learns the kind of a field from its resource, and an enum's labels" do
    module =
      compile(
        ~S|<p>{text(batch.stage)} {text(batch.brew_date)} {text(batch.volume_l)} {text(on)} {text(batch.recipe)}</p>|
      )

    kinds =
      for {:fun, :string, {:text, _}, [_, {:lit, :string, kind}, labels]} <- funs(module),
          do: {kind, labels}

    assert [
             {"enum", {:list_lit, _, stage_labels}},
             {"date", _},
             {"integer", _},
             {"boolean", _},
             {"record", _}
           ] = kinds

    assert Enum.map(stage_labels, &elem(&1, 2)) |> Enum.take(4) ==
             ["planned", "Planned", "brewing", "Brewing"]
  end

  test "`label` is the humanized field, at compile time" do
    module = compile(~S|<p>{label(:brew_date)} {label(:late?)}</p>|)

    assert [
             {:fun, :string, {:label, _}, [_, {:lit, :string, "Brew date"}]},
             {:fun, :string, {:label, _}, [_, {:lit, :string, "Late"}]}
           ] = funs(module)
  end

  test "Solid calls them from the app's functions.ts" do
    module = compile(~S|<p>{text(batch.stage)} {label(:stage)}</p>|)
    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)

    assert tsx =~ ~s|fn.text(p.batch.stage, "enum", ["planned", "Planned",|
    assert tsx =~ ~s|fn.label("stage", "Stage")|
    assert files["tmp/fixture_app/solid/functions.ts"] =~ "__pyroManiacText"
  end
end
