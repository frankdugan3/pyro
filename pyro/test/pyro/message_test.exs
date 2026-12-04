defmodule Pyro.MessageTest do
  use ExUnit.Case, async: true

  alias Pyro.Message

  test "a .match key that is an integer is an exact count" do
    assert {:ok, {:match, :count, variants}} =
             Message.parse(
               ".match {$count :integer}\n0 {{No results}}\none {{{$count} result}}\n* {{{$count} results}}"
             )

    assert [{"0", ["No results"]}, {"one", _}, {"other", _}] = variants
    assert Message.exact?("0") and Message.exact?("12")
    refute Message.exact?("01") or Message.exact?("one") or Message.exact?("-1")
  end

  test "a key that is neither a category nor a count names both" do
    assert {:error, why} = Message.parse(".match {$count :integer}\nsome {{a}}\n* {{b}}")
    assert why =~ "`some` is not a plural category or a count"
  end
end
