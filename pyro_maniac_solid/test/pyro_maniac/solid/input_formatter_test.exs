defmodule PyroManiac.Solid.InputFormatterTest do
  use ExUnit.Case, async: true

  alias PyroManiac.Solid.InputFormatter

  doctest InputFormatter

  # The built-in camel case formatter of AshTypescript turns the dot of a
  # sort path into a slash (`Macro.underscore/1`): a relationship column
  # could not be sorted.
  test "the built-in camel case formatter breaks a sort path; this one keeps it" do
    refute InputFormatter.path_safe?(:camel_case)
    assert InputFormatter.path_safe?({InputFormatter, :parse})

    assert AshTypescript.FieldFormatter.format_sort_string(
             ["-recipe.name", "brewDate"],
             {InputFormatter, :parse}
           ) == "-recipe.name,brew_date"
  end

  test "check!/1 names the fix" do
    assert InputFormatter.check!({InputFormatter, :parse}) == :ok

    assert_raise ArgumentError,
                 ~r/input_field_formatter: \{PyroManiac.Solid.InputFormatter, :parse\}/,
                 fn ->
                   InputFormatter.check!(:camel_case)
                 end
  end
end
