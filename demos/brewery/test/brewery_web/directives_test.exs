defmodule BreweryWeb.DirectivesTest do
  # Brewery is the example of every directive of pyro_maniac: each one that
  # an app writes is used in its pages, and the example of each directive's
  # moduledoc is Brewery's code.
  use ExUnit.Case, async: true

  @source Path.wildcard("lib/brewery_web/**/*.ex") |> Enum.map_join("\n", &File.read!/1)

  defp norm(text), do: text |> String.replace(~r/\s+/, " ") |> String.trim()

  test "every directive that an app writes is used in Brewery" do
    for module <- PyroManiac.Template.Ash.directive_modules(),
        spec = module.spec(),
        not spec[:internal] do
      written = PyroManiac.Directive.written(spec[:name])
      assert @source =~ ~r/#{Regex.escape(written)}[=\s>\/]/, "#{written} is not used in Brewery"
    end

    assert @source =~ "pm_run(", "pm_run(...) is not used in Brewery"
  end

  test "the example of each directive's moduledoc is Brewery's code" do
    source = norm(@source)

    for module <-
          PyroManiac.Template.Ash.directive_modules() ++ [PyroManiac.Directives.RunHandler],
        example = PyroManiac.Directive.example(module),
        line <- String.split(example, "\n"),
        line =
          line
          |> norm()
          |> String.trim_trailing(">")
          |> String.trim_trailing("/")
          |> String.trim(),
        line != "" do
      assert String.contains?(source, line),
             "the example of #{inspect(module)} is not in Brewery: #{line}"
    end
  end
end
