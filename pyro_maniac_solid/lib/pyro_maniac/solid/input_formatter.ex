defmodule PyroManiac.Solid.InputFormatter do
  @moduledoc """
  The input field formatter of AshTypescript for PyroManiac.Solid: camel
  case to snake case, for each segment of a path.

  AshTypescript reads the names of a request (the inputs, the filter, and
  each name of a sort) with its input formatter. The built-in `:camel_case`
  formatter uses `Macro.underscore/1`, which turns the dot of a path into a
  slash: the sort `recipe.name` (a column of a relationship, sorted by the
  label of the record) becomes `recipe/name`, and the read fails. This
  formatter converts each segment:

      iex> PyroManiac.Solid.InputFormatter.parse("recipe.batchCount")
      "recipe.batch_count"

      iex> PyroManiac.Solid.InputFormatter.parse("brewDate")
      "brew_date"

      iex> PyroManiac.Solid.InputFormatter.parse("late?")
      "late?"

  Configure it in the application (`check!/0` raises on a formatter that
  breaks a path):

      config :ash_typescript, input_field_formatter: {PyroManiac.Solid.InputFormatter, :parse}
  """
  @moduledoc group: "PyroManiac"

  @doc "A name of the client (camel case, maybe a path) as the name of Ash."

  def parse(name) do
    name
    |> to_string()
    |> String.split(".")
    |> Enum.map_join(".", &Macro.underscore/1)
  end

  @doc """
  Whether an input formatter of AshTypescript keeps the paths of a sort
  (`recipe.name`).
  """

  def path_safe?(formatter) do
    AshTypescript.FieldFormatter.format_sort_string("-recipe.batchCount", formatter) ==
      "-recipe.batch_count"
  rescue
    _ -> false
  end

  @doc """
  Raises when the input formatter of AshTypescript breaks the path of a
  sort: a relationship column could not be sorted (a failed read, "No such
  field recipe/name").
  """

  def check!(formatter \\ AshTypescript.input_field_formatter()) do
    if path_safe?(formatter) do
      :ok
    else
      raise ArgumentError, """
      PyroManiac.Solid: the input field formatter of AshTypescript \
      (#{inspect(formatter)}) turns the sort `recipe.name` (a relationship \
      column) into `recipe/name`, so the read fails. Set:

          config :ash_typescript, input_field_formatter: {PyroManiac.Solid.InputFormatter, :parse}
      """
    end
  end
end
