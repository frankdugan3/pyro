defmodule Pyro.Studio.DesignTest do
  use ExUnit.Case, async: false

  alias Pyro.Studio.Design
  alias Pyro.Studio.Design.Schema

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    file = Path.join(tmp, "design.json")
    File.cp!(Path.expand("../../../pyro/test/support/design.json", __DIR__), file)
    previous = Application.get_env(:pyro_studio, :design_path)
    Application.put_env(:pyro_studio, :design_path, file)
    on_exit(fn -> Application.put_env(:pyro_studio, :design_path, previous) end)
    {:ok, ^file, text} = Design.read()
    {:ok, data} = Design.decode(text)
    %{design_file: file, text: text, data: data}
  end

  defp role_index(data, name),
    do: data |> Schema.get(["roles"]) |> Enum.find_index(&(&1["name"] == name))

  test "build/2 gives the view of a draft", %{data: data} do
    assert {:ok, view} = Design.build(data)

    assert view.problems == []
    assert Enum.map(view.themes, & &1.name) == [:light, :dark]

    assert %{name: :primary, seed: {0.55, 0.16, 262.0}} =
             Enum.find(view.roles, &(&1.name == :primary))

    assert Enum.all?(view.pairs, & &1.ok)
  end

  test "an unchanged draft encodes to the file", %{data: data, text: text} do
    assert Design.encode(data) == text
  end

  test "every key of the file has a spec", %{data: data} do
    walk = fn walk, value, path ->
      assert %{type: type} = Schema.at(path, data), "no spec at #{inspect(path)}"

      # Leaves (a seed, a step reference, a list of names) have one input.
      case if(type in [:object, :list, :map] or (type == :value and is_list(value)), do: value) do
        %Jason.OrderedObject{values: values} ->
          Enum.each(values, fn {k, v} -> walk.(walk, v, path ++ [k]) end)

        list when is_list(list) ->
          list |> Enum.with_index() |> Enum.each(fn {v, i} -> walk.(walk, v, path ++ [i]) end)

        _ ->
          :ok
      end
    end

    walk.(walk, data, [])

    {:ok, components} =
      Design.decode(File.read!(Path.expand("../../../pyro_components/design.json", __DIR__)))

    walk.(walk, components, [])
  end

  test "set/3 converts each kind of input by its spec", %{data: data, text: text} do
    i = role_index(data, "primary")

    assert {:ok, data} =
             Design.set(data, ["roles", i, "seed"], %{
               "l" => "0.6",
               "c" => "0.12345",
               "h" => "140"
             })

    assert {:ok, data} = Design.set(data, ["ladder", "steps", 0, "dark"], %{"value" => "15.5"})

    assert {:ok, data} =
             Design.set(data, ["scales", "radius", "control", "value"], %{
               "kind" => "length",
               "number" => "0.5",
               "unit" => "rem"
             })

    assert {:ok, data} =
             Design.set(data, ["scales", "font_size", "body", "value"], %{
               "kind" => "fluid",
               "min" => "1",
               "max" => "1.25",
               "unit" => "rem"
             })

    assert {:ok, data} = Design.set(data, ["themes", 1, "default"], %{"value" => "false"})

    changed = Design.encode(data)

    assert changed =~
             ~s("seed": {\n        "l": 0.6,\n        "c": 0.1235,\n        "h": 140\n      })

    assert changed =~ ~s("dark": 15.5)
    assert changed =~ ~s("value": "0.5rem")

    assert changed =~
             ~s("value": {\n          "fluid": [\n            "1rem",\n            "1.25rem")

    refute Schema.get(data, ["themes", 1, "default"])

    assert {:error, {:invalid_number, "x"}} =
             Design.set(data, ["ladder", "steps", 0, "dark"], %{"value" => "x"})

    assert {:error, {:unknown_path, _}} = Design.set(data, ["nope"], %{"value" => "1"})
    assert text != changed
  end

  test "scale names leave out the documentation keys", %{data: data} do
    assert {:ok, data} =
             Design.set(data, ["scales", "radius", "description"], %{"value" => "Corners."})

    names = Design.names(data)
    refute "description" in names.scales["radius"]
    assert "control" in names.scales["radius"]
  end

  test "the library's design builds with no problems" do
    {:ok, data} =
      Design.decode(File.read!(Path.expand("../../../pyro_components/design.json", __DIR__)))

    assert {:ok, view} = Design.build(data)
    assert view.problems == []
    assert "plus" in Design.names(data).icons
    assert Schema.at(["default_theme"], data).type == :enum
    assert Schema.at(["concepts", 0, "sizes", 0, "block_size"], data).type == :ref
  end

  test "an empty optional input removes its key", %{data: data} do
    assert {:ok, data} = Design.set(data, ["theme_attribute"], %{"value" => "data-theme"})
    assert Schema.get(data, ["theme_attribute"]) == "data-theme"
    assert {:ok, data} = Design.set(data, ["theme_attribute"], %{"value" => ""})
    refute Enum.any?(data.values, &(elem(&1, 0) == "theme_attribute"))
  end

  test "step references take a step, an alpha, a mix or none", %{data: data} do
    path = ["concepts", 0, "variants", 0, "fill"]

    assert {:ok, data} =
             Design.set(data, path, %{
               "kind" => "mix",
               "step" => "contrast",
               "step_b" => "surface",
               "percent" => "20"
             })

    assert Design.color_ref_parts(Schema.get(data, path)) == %{
             kind: "mix",
             step: "contrast",
             step_b: "surface",
             percent: 20
           }

    assert {:ok, data} = Design.set(data, path, %{"kind" => "none"})
    assert Schema.get(data, path) == "none"
  end

  test "add/3, remove/2 and move/4 change lists and maps", %{data: data} do
    assert {:ok, data} = Design.add(data, ["roles"])

    assert %{"name" => "role_1"} =
             data |> Schema.get(["roles"]) |> List.last() |> Map.new(& &1) |> Map.take(["name"])

    assert {:ok, data} = Design.add(data, ["scales", "radius"], "huge")
    assert Schema.get(data, ["scales", "radius", "huge", "value"]) == "1rem"
    assert Schema.get(data, ["scales", "radius", "huge", "description"]) == ""
    assert {:error, {:duplicate_key, "huge"}} = Design.add(data, ["scales", "radius"], "huge")

    assert {:error, {:reserved_key, "description"}} =
             Design.add(data, ["scales", "radius"], "description")

    assert {:ok, data} = Design.add(data, ["icons"], "spark")
    assert Schema.get(data, ["icons", "spark", "path"]) =~ "M"
    assert {:ok, data} = Design.add(data, ["concepts", 0, "sizes"])

    assert %{"name" => "size_1"} =
             data |> Schema.get(["concepts", 0, "sizes"]) |> List.last() |> Map.new(& &1)

    assert {:ok, data} = Design.add(data, ["themes", 0, "remaps"], "primary")
    assert Schema.get(data, ["themes", 0, "remaps", "primary"]) == "neutral"

    names = fn data -> data |> Schema.get(["roles"]) |> Enum.map(& &1["name"]) end
    [first, second, third | _] = names.(data)
    assert {:ok, moved} = Design.move(data, ["roles"], 0, 2)
    assert Enum.take(names.(moved), 3) == [second, third, first]
    assert {:ok, moved} = Design.move(moved, ["roles"], 2, 0)
    assert Enum.take(names.(moved), 3) == [first, second, third]
    assert {:ok, ^data} = Design.move(data, ["roles"], 0, 99)

    count = length(names.(data))
    assert {:ok, data} = Design.remove(data, ["roles", count - 1])
    assert length(names.(data)) == count - 1
  end

  test "renaming a step, a role or a theme renames its references", %{data: data} do
    step = fn data, name ->
      data |> Schema.get(["ladder", "steps"]) |> Enum.find_index(&(&1["name"] == name))
    end

    # The tints, the mode ladder overrides and the concept step references
    # name `contrast` and `subtle`.
    {:ok, renamed} =
      Design.set(data, ["ladder", "steps", step.(data, "contrast"), "name"], %{"value" => "text"})

    {:ok, renamed} =
      Design.set(renamed, ["ladder", "steps", step.(renamed, "subtle"), "name"], %{
        "value" => "soft"
      })

    text = Design.encode(renamed)

    # The mode named `contrast` keeps its name; the step references change.
    for key <- ~w(step fill text border), do: refute(text =~ ~s("#{key}": "contrast"))
    refute text =~ ~s("subtle")
    assert "soft" in Schema.get(renamed, ["ladder", "tints", 0, "steps"])
    mode = renamed |> Schema.get(["modes"]) |> Enum.find(&(&1["name"] == "contrast"))
    assert Schema.get(mode, ["ladder", "more", "text"])
    refute Schema.get(mode, ["ladder", "more", "contrast"])
    assert text =~ ~s("step": "text")

    i = data |> Schema.get(["roles"]) |> Enum.find_index(&(&1["name"] == "primary"))
    {:ok, renamed} = Design.set(data, ["roles", i, "name"], %{"value" => "brand"})
    assert renamed |> Schema.get(["intents"]) |> Enum.any?(&(&1["role"] == "brand"))
    refute Design.encode(renamed) =~ ~s("primary")
    assert {:ok, view} = Design.build(renamed)
    assert view.problems == []

    {:ok, renamed} = Design.set(data, ["themes", 0, "name"], %{"value" => "day"})
    assert {:ok, %{themes: [%{name: :day} | _]}} = Design.build(renamed)
  end

  test "a draft that fails a check has the problems and the failing pairs", %{data: data} do
    i = data |> Schema.get(["ladder", "steps"]) |> Enum.find_index(&(&1["name"] == "contrast"))
    {:ok, data} = Design.set(data, ["ladder", "steps", i, "light"], %{"value" => "70"})

    assert {:ok, view} = Design.build(data)
    assert [problem | _] = view.problems
    assert problem =~ "contrast"
    assert [%{ok: false} | _] = view.pairs
  end

  test "save/2 writes when the file is unchanged, else refuses", ctx do
    {:ok, data} = Design.set(ctx.data, ["ladder", "steps", 0, "dark"], %{"value" => "15"})
    assert :ok = Design.save(data, ctx.text)
    assert File.read!(ctx.design_file) =~ ~s("dark": 15)

    assert {:error, :conflict} = Design.save(ctx.data, ctx.text)
    assert File.read!(ctx.design_file) =~ ~s("dark": 15)
  end
end
