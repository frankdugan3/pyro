defmodule Pyro.Dsl.LibraryErrorsTest do
  # One test for each DSL error of a library (`Pyro.Library`):
  # `Pyro.Library.Info.ir/1` raises them, and `Pyro.Library.Info.check/1`
  # returns the checks across components as error data with its code.
  use ExUnit.Case, async: true

  alias Pyro.Library.Info

  @design Path.expand("../../support/design.json", __DIR__)

  defp unique(prefix),
    do: "Pyro.Dsl.LibraryErrorsTest.#{prefix}#{System.unique_integer([:positive])}"

  defp compile!(source) do
    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      send(self(), {:modules, Code.compile_string(source, "library_errors_test.ex")})
    end)

    receive do
      {:modules, [{module, _} | _]} -> module
    end
  end

  # A component named `name`.
  defp component!(module, name) do
    compile!("""
    defmodule #{module} do
      use Pyro.Component, design: #{inspect(@design)}

      component #{inspect(name)} do
        description "C."
        guide "C."
        template ~PYRO"<div>x</div>"
      end
    end
    """)
  end

  # A library of `components`, with `body` in its `library` section.
  defp library!(components, body \\ "", design \\ @design) do
    compile!("""
    defmodule #{unique("Lib")} do
      use Pyro.Library,
        design: #{inspect(design)},
        components: #{inspect(components)}

      description "A library."
      guide "A guide."
    #{body}
    end
    """)
  end

  @tag dsl_error: :library_unknown_component
  test "a library lists Pyro components" do
    lib = library!([String])

    e = assert_raise Spark.Error.DslError, fn -> Info.ir(lib) end
    assert Pyro.Dsl.Error.code(e) == :library_unknown_component
    assert e.message =~ "the library lists String, which is not a Pyro component."
    assert e.message =~ "add `use Pyro.Component` to it"
  end

  @tag dsl_error: :invalid_locales
  test "the default locale is one of the locales" do
    button = component!(unique("Button"), :lib_locales_button)
    lib = library!([button], ~S'  locales ["de", "fr"]')

    e = assert_raise Spark.Error.DslError, fn -> Info.ir(lib) end
    assert Pyro.Dsl.Error.code(e) == :invalid_locales
    assert e.message =~ ~s|the default locale "en" is not in `locales` (["de", "fr"]).|
  end

  @tag dsl_error: :library_duplicate_tag
  test "two components of a library have their own tag names" do
    a = component!(unique("A"), :lib_dup)
    b = component!(unique("B"), :lib_dup)

    errors = library!([a, b]) |> Info.ir() |> Info.check()

    assert [error] = Enum.filter(errors, &(&1[:code] == :library_duplicate_tag))
    assert error[:why] =~ "#{inspect(b)} has the root class"
    assert error[:why] =~ "which another component in the library uses."
  end

  @tag dsl_error: :design_theme_property
  @tag :tmp_dir
  test "a theme sets only themeable custom properties", %{tmp_dir: dir} do
    module = unique("Themed")
    component!(module, :lib_themed)

    design =
      @design
      |> File.read!()
      |> Jason.decode!()
      |> update_in(["themes"], fn themes ->
        Enum.map(themes, fn
          %{"name" => "dark"} = t ->
            Map.put(t, "component_properties", [
              %{"component" => module, "name" => "gap", "value" => "1rem"}
            ])

          t ->
            t
        end)
      end)

    path = Path.join(dir, "design.json")
    File.write!(path, Jason.encode!(design, pretty: true))

    errors = library!([Module.concat([module])], "", path) |> Info.ir() |> Info.check()

    assert [error] = Enum.filter(errors, &(&1[:code] == :design_theme_property))
    assert error[:path] == [:themes, :dark, :component_properties]

    assert error[:why] ==
             "theme :dark sets :gap of #{module}, which is not a themeable custom property."

    assert Pyro.Dsl.Error.build(error).message =~ "with `themeable? true`"
  end
end
