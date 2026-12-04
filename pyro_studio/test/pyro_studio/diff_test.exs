defmodule Pyro.Studio.DiffTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Diff

  test "equal texts give no diff" do
    assert Diff.unified("a\nb\n", "a\nb\n") == ""
  end

  test "one changed line with context" do
    old = Enum.map_join(1..10, "", &"line #{&1}\n")
    new = String.replace(old, "line 5\n", "line five\n")

    assert Diff.unified(old, new, "lib/x.ex") == """
           --- a/lib/x.ex
           +++ b/lib/x.ex
           @@ -2,7 +2,7 @@
            line 2
            line 3
            line 4
           -line 5
           +line five
            line 6
            line 7
            line 8
           """
  end

  test "separate hunks for distant changes" do
    old = Enum.map_join(1..20, "", &"#{&1}\n")

    new =
      old |> String.replace("2\n", "two\n", global: false) |> String.replace("19\n", "nineteen\n")

    diff = Diff.unified(old, new)
    assert length(Regex.scan(~r/^@@/m, diff)) == 2
    assert diff =~ "@@ -1,5 +1,5 @@"
    assert diff =~ "@@ -16,5 +16,5 @@"
  end

  test "new file" do
    assert Diff.unified("", "a\nb\n", "f") == "--- a/f\n+++ b/f\n@@ -0,0 +1,2 @@\n+a\n+b\n"
  end

  test "insertion" do
    diff = Diff.unified("a\nb\nc\n", "a\nb\nnew\nc\n")
    assert diff =~ "@@ -1,3 +1,4 @@\n a\n b\n+new\n c\n"
  end
end
