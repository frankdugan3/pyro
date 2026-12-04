defmodule Pyro.Studio.ScaffoldTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.MCP.Tools
  alias Pyro.Studio.Scaffold

  setup do
    script = Path.expand("../fixtures/bin/fake_scaffold", __DIR__)
    Application.put_env(:pyro_studio, :scaffold_command, {script, []})
    on_exit(fn -> Application.delete_env(:pyro_studio, :scaffold_command) end)
  end

  test "builds the task arguments from the form" do
    assert {:ok, args,
            %{
              module: "Pyro.Components.DatePicker",
              name: "date_picker",
              file: "lib/pyro/components/date_picker.ex"
            }} =
             Scaffold.args(%{
               "module" => " Pyro.Components.DatePicker ",
               "description" => "Picks a date.",
               "guide" => "",
               "from" => "Pyro.Components.TextInput"
             })

    assert args == [
             "Pyro.Components.DatePicker",
             "--yes",
             "--name",
             "date_picker",
             "--description",
             "Picks a date.",
             "--from",
             "Pyro.Components.TextInput"
           ]
  end

  test "validates the module and the name" do
    assert {:error, "Enter a module name" <> _} = Scaffold.args(%{"module" => "card"})

    assert {:error, "The name must be snake_case" <> _} =
             Scaffold.args(%{"module" => "Pyro.Components.Card", "name" => "Card"})
  end

  test "runs the task in the library" do
    assert {:ok, %{module: "Pyro.Components.Card", output: output}} =
             Scaffold.create(%{"module" => "Pyro.Components.Card"})

    assert output =~ "args=Pyro.Components.Card --yes --name card"
  end

  test "the scaffold_component MCP tool creates, then validates" do
    assert {:ok, [{:text, created} | _validation]} =
             Tools.scaffold_component(%{module: "Pyro.Components.Card"})

    assert created ==
             "Created Pyro.Components.Card (name :card) in pyro_components/lib/pyro/components/card.ex."

    assert {:error, "* Pyro.Components.Taken already exists."} =
             Tools.scaffold_component(%{module: "Pyro.Components.Taken"})
  end

  test "reports Igniter issues and failures" do
    assert {:error, "* Pyro.Components.Taken already exists."} =
             Scaffold.create(%{"module" => "Pyro.Components.Taken"})

    assert {:error, message} = Scaffold.create(%{"module" => "Pyro.Components.Crash"})
    assert message =~ "boom"
  end
end
