defmodule Pyro.Components.ReleasedPartsTest do
  # Apps style and select the parts of a component (`data-part` in
  # LiveView and Solid), and pyro_maniac and Brewery test against them.
  # Renaming one breaks them silently, so the released parts are listed in
  # `test/released_parts.exs` and this test fails when a released
  # component or part is removed or renamed.
  use ExUnit.Case, async: true

  @released_file Path.expand("../../released_parts.exs", __DIR__)
  @external_resource @released_file
  @released @released_file |> Code.eval_file() |> elem(0)

  # The part names of each component, by name. Only names go into the test
  # bodies: the whole IR would be copied into each of them.
  @parts_of Map.new(
              Pyro.Library.Info.ir(Pyro.Components).components,
              &{&1.name, Enum.map(&1.parts, fn part -> part.name end)}
            )

  test "the released list names each component once" do
    names = Keyword.keys(@released)
    assert names -- Enum.uniq(names) == []
  end

  for {name, parts} <- @released do
    @name name
    @parts parts
    @current Map.get(@parts_of, name)
    test "the released parts of #{name} are still there" do
      assert @current,
             "the released component #{@name} is gone or renamed. A component is public: " <>
               "keep it, or remove it from test/released_parts.exs with a major version."

      missing = @parts -- @current

      assert missing == [],
             "the released parts #{inspect(missing)} of #{@name} are gone or renamed. A part is " <>
               "public: keep it, or remove it from test/released_parts.exs with a major version."
    end
  end
end
