defmodule PyroManiac.Navigation.EditorTest do
  # `write/1` runs in a temporary directory (`File.cd!/2` is global).
  use ExUnit.Case, async: false

  import Igniter.Test

  alias PyroManiac.Navigation.Editor

  doctest Editor

  @source """
  defmodule MyAppWeb.Navigation do
    use PyroManiac.Navigation

    nav do
      item :home do
        path "/"
        module MyAppWeb.Home
      end

      group :vendors do
        label "Vendor"

        # The list of all vendors.
        item :vendors do
          path "/vendors"
          module MyAppWeb.Vendors
        end

        item :vendor_types do
          path "/vendor-types"
          module MyAppWeb.VendorTypes
        end
      end

      group :customers do
        label "Customer"

        item :customers do
          path "/customers"
          module MyAppWeb.Customers
        end

        MyAppWeb.Navigation.More.groups()
      end
    end
  end
  """

  defp project, do: test_project(files: %{"lib/my_app_web/navigation.ex" => @source})

  defp source(igniter) do
    igniter.rewrite
    |> Rewrite.source!("lib/my_app_web/navigation.ex")
    |> Rewrite.Source.get(:content)
  end

  defp order(source) do
    ~r/(?:item|group) :(\w+)/
    |> Regex.scan(source, capture: :all_but_first)
    |> List.flatten()
  end

  test "moves an item before an item of another group, with its comment" do
    igniter =
      Editor.move(
        project(),
        MyAppWeb.Navigation,
        [:vendors, :vendors],
        [:customers, :customers],
        :before
      )

    assert igniter.issues == []
    source = source(igniter)

    assert order(source) == ~w(home vendors vendor_types customers vendors customers)
    assert source =~ ~r/label\(?"Customer"\)?\s+# The list of all vendors.\s+item :vendors do/
  end

  test "moves a group after an item at the top level" do
    igniter = Editor.move(project(), MyAppWeb.Navigation, [:customers], [:home], :after)

    assert igniter.issues == []
    assert order(source(igniter)) == ~w(home customers customers vendors vendors vendor_types)
  end

  test "moves an item into a group, after the other code of the group" do
    igniter = Editor.move(project(), MyAppWeb.Navigation, [:home], [:customers], :into)

    assert igniter.issues == []
    assert source(igniter) =~ ~r/More\.groups\(\)\s+item :home do/
  end

  test "removes a group that has no node after the move" do
    igniter =
      project()
      |> Editor.move(MyAppWeb.Navigation, [:vendors, :vendor_types], [:home], :after)
      |> Editor.move(MyAppWeb.Navigation, [:vendors, :vendors], [:home], :after)

    assert igniter.issues == []
    source = source(igniter)
    assert order(source) == ~w(home vendors vendor_types customers customers)
    refute source =~ ~s("Vendor")
  end

  test "keeps a group that has other code" do
    igniter =
      Editor.move(
        project(),
        MyAppWeb.Navigation,
        [:customers, :customers],
        [:vendors],
        :into
      )

    assert igniter.issues == []
    assert source(igniter) =~ "group :customers do"
  end

  test "puts an item into a new group" do
    igniter =
      Editor.new_group(
        project(),
        MyAppWeb.Navigation,
        [:home],
        [:vendors],
        "Shop Floor"
      )

    assert igniter.issues == []
    source = source(igniter)
    assert order(source) == ~w(vendors vendors vendor_types shop_floor home customers customers)
    assert source =~ ~r/group :shop_floor do\s+label\(?"Shop Floor"\)?\s+item :home do/
  end

  test "refuses a name that is already in the group" do
    igniter =
      Editor.move(
        project(),
        MyAppWeb.Navigation,
        [:customers, :customers],
        [:home],
        :after
      )

    assert [issue] = igniter.issues
    assert issue =~ "already has a node named :customers"
  end

  test "refuses a move into itself" do
    igniter =
      Editor.move(
        project(),
        MyAppWeb.Navigation,
        [:vendors],
        [:vendors, :vendor_types],
        :after
      )

    assert [issue] = igniter.issues
    assert issue =~ "cannot move into itself"
  end

  test "refuses a node that is not in the source" do
    igniter =
      Editor.move(project(), MyAppWeb.Navigation, [:customers, :more], [:home], :after)

    assert [issue] = igniter.issues
    assert issue =~ ":more is not in the source"
  end

  test "refuses into an item" do
    igniter = Editor.move(project(), MyAppWeb.Navigation, [:customers], [:home], :into)

    assert [issue] = igniter.issues
    assert issue =~ ":home is not a group"
  end

  describe "write/1" do
    @tag :tmp_dir
    test "writes the moved source to its file", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "lib/my_app_web/navigation.ex")
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, @source)

      result =
        File.cd!(tmp_dir, fn ->
          Editor.rewrite(MyAppWeb.Navigation, [:customers], [:home], :after)
        end)

      assert {:ok, ["lib/my_app_web/navigation.ex"]} = result
      assert order(File.read!(path)) == ~w(home customers customers vendors vendors vendor_types)
    end

    test "writes nothing when the igniter has an issue" do
      igniter = Editor.move(project(), MyAppWeb.Navigation, [:customers], [:home], :into)

      assert {:error, [issue]} = Editor.write(igniter)
      assert issue =~ ":home is not a group"
    end
  end
end
