defmodule Pyro.Studio.EditTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Edit

  @source File.read!(Path.expand("../fixtures/library/lib/pyro/components/button.ex", __DIR__))

  test "add_prop inserts after the last prop and keeps everything else" do
    assert {:ok, out} =
             Edit.add_prop(@source, "size", "atom", %{
               "default" => ":md",
               "values" => [":sm", ":md"]
             })

    assert out =~ """
               prop :disabled, :boolean do
                 doc "Disables the button."
               end
               prop :size, :atom, default: :md, values: [:sm, :md]

               template do
           """

    assert out =~ "# The visual intent of the button."

    assert String.replace(out, "    prop :size, :atom, default: :md, values: [:sm, :md]\n", "") ==
             @source
  end

  test "add_prop accepts code types and refuses duplicates and bad names" do
    assert {:ok, out} = Edit.add_prop(@source, :tags, "{:list, :string}", [])
    assert out =~ "prop :tags, {:list, :string}\n"
    assert {:error, {:prop_exists, :intent}} = Edit.add_prop(@source, "intent", "string")
    assert {:error, {:invalid_name, _}} = Edit.add_prop(@source, "Bad-Name", "string")
    assert {:error, {:invalid_code, _, _}} = Edit.add_prop(@source, "x", "{:list,")
  end

  test "set_component_option replaces an existing option" do
    assert {:ok, out} = Edit.set_component_option(@source, "description", "Runs an action.")

    assert out ==
             String.replace(
               @source,
               ~s(description "Triggers an action."),
               ~s(description "Runs an action.")
             )
  end

  test "set_component_option inserts a new option first in the block" do
    assert {:ok, out} = Edit.set_component_option(@source, "guide", "Use for the main action.")

    assert out =~
             ~s(  component :button do\n    guide "Use for the main action."\n    description)
  end

  test "set_component_option takes raw code" do
    assert {:ok, out} = Edit.set_component_option(@source, "render", nil, code: ":shadow")
    assert out =~ "    render :shadow\n"
  end

  test "set_component_option refuses block options" do
    assert {:error, {:block_option, :template}} =
             Edit.set_component_option(@source, "template", "x")
  end

  test "ignores nested component calls inside the template" do
    source = """
    defmodule X do
      use Pyro.Component

      component :x do

        template do
          component Other do
            bind :a
          end
        end
      end
    end
    """

    assert {:ok, out} = Edit.add_prop(source, "a", "string")
    assert out =~ "  component :x do\n\n    prop :a, :string\n    template do\n"
  end

  test "works on an empty component block" do
    source = "defmodule X do\n  component do\n  end\nend\n"
    assert {:ok, out} = Edit.add_prop(source, "a", "string")
    assert out == "defmodule X do\n  component do\n    prop :a, :string\n  end\nend\n"
  end

  test "reports a missing block" do
    assert {:error, :component_block_not_found} =
             Edit.add_prop("defmodule X do\nend\n", "a", "string")

    assert {:error, {:parse_error, _}} = Edit.add_prop("defmodule X do", "a", "string")
  end
end
