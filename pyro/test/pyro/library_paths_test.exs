defmodule Pyro.LibraryPathsTest do
  # A library's paths (`design:`, `messages_path`) are from its project root.
  # Another project reads the library from its own directory (`mix pyro.dist`
  # of an app), so they do not depend on the current directory. Not async:
  # the test changes the current directory.
  use ExUnit.Case, async: false

  alias Pyro.Library.Info

  test "a library reads its design and messages from any current directory" do
    [{component, _}] =
      Code.compile_string("""
      defmodule Pyro.LibraryPathsTest.C do
        use Pyro.Component, design: "test/support/design.json"

        component :c do
          description "C."
          guide "C."
          template ~PYRO"<div>x</div>"
        end
      end
      """)

    [{library, _}] =
      Code.compile_string("""
      defmodule Pyro.LibraryPathsTest.Lib do
        use Pyro.Library, design: "test/support/design.json", components: [#{inspect(component)}]

        description "A library."
        guide "A guide."
      end
      """)

    root = File.cwd!()

    File.cd!(System.tmp_dir!(), fn ->
      assert Info.design(library) == "test/support/design.json"
      assert Info.design_path(library) == Path.join(root, "test/support/design.json")
      assert Info.messages_path(library) == Path.join(root, "priv/gettext")
      assert %Pyro.IR.Library{} = Info.ir(library)
    end)
  end
end
