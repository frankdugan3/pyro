defmodule Pyro.Studio.Design.InheritTest do
  use ExUnit.Case, async: true

  alias Pyro.Studio.Design
  alias Pyro.Studio.Design.Inherit
  alias Pyro.Studio.Design.Schema

  @moduletag :tmp_dir

  # An app design that extends the test design: it overrides the primary
  # seed and adds a role and an icon.
  @app """
  {
    "extends": "base.json",
    "prefix": "app",
    "roles": [
      {"name": "primary", "seed": {"l": 0.6, "c": 0.12, "h": 140}},
      {"name": "brand", "seed": {"l": 0.6, "c": 0.1, "h": 30}, "description": "The brand.", "guide": "Use it for the logo."}
    ]
  }
  """

  setup %{tmp_dir: tmp} do
    File.cp!(
      Path.expand("../../../../pyro/test/support/design.json", __DIR__),
      Path.join(tmp, "base.json")
    )

    file = Path.join(tmp, "design.json")
    File.write!(file, @app)
    {:ok, own} = Design.decode(@app)
    {:ok, base} = Inherit.base(own, file)
    %{design_file: file, own: own, base: base, inherit: Inherit.new(own, base)}
  end

  defp index(data, path, name),
    do: data |> Schema.get(path) |> Enum.find_index(&(&1["name"] == name))

  test "base/2 reads the design that the draft extends", %{base: base, tmp_dir: tmp} do
    assert base.from == Path.join(tmp, "base.json")
    assert base.data["prefix"] == "pyro"

    assert {:ok, nil} = Inherit.base(Schema.object(prefix: "x"), "design.json")

    assert {:error, message} =
             Inherit.base(Schema.object(extends: "missing.json"), Path.join(tmp, "design.json"))

    assert message =~ "missing.json"
  end

  test "the effective design merges the base and the extension", %{inherit: inherit} do
    eff = inherit.effective
    assert eff["prefix"] == "app"
    assert eff["extends"] == "base.json"
    assert Enum.map(eff["roles"], & &1["name"]) == ~w(neutral primary danger brand)
    assert eff["themes"] == inherit.base["themes"]
  end

  test "origin/2 tells inherited, overridden and own values apart", %{inherit: inherit} do
    eff = inherit.effective
    neutral = index(eff, ["roles"], "neutral")
    primary = index(eff, ["roles"], "primary")
    brand = index(eff, ["roles"], "brand")

    assert Inherit.origin(inherit, ["prefix"]) == :overridden
    assert Inherit.origin(inherit, ["extends"]) == :own
    assert Inherit.origin(inherit, ["themes"]) == :inherited
    assert Inherit.origin(inherit, ["roles", neutral, "seed"]) == :inherited
    assert Inherit.origin(inherit, ["roles", primary]) == :overridden
    assert Inherit.origin(inherit, ["roles", primary, "seed"]) == :overridden
    assert Inherit.origin(inherit, ["roles", primary, "description"]) == :inherited
    assert Inherit.origin(inherit, ["roles", brand]) == :own
    assert Inherit.origin(nil, ["prefix"]) == nil
  end

  test "editing an inherited value overrides it in the extension", %{inherit: inherit} do
    neutral = index(inherit.effective, ["roles"], "neutral")

    assert {:ok, own} =
             Inherit.set(inherit, ["roles", neutral, "description"], %{"value" => "Grays."})

    # A named entry with the name, then the value: the rest stays inherited.
    assert Enum.find(own["roles"], &(&1["name"] == "neutral")).values == [
             {"name", "neutral"},
             {"description", "Grays."}
           ]

    assert {:ok, own} = Inherit.set(inherit, ["themes", 1, "description"], %{"value" => "Dim."})
    assert [%{values: [{"name", "dark"}, {"description", "Dim."}]}] = own["themes"]

    # A scale value: objects are created on the way.
    assert {:ok, own} =
             Inherit.set(inherit, ["scales", "duration", "fast", "value"], %{
               "kind" => "time",
               "number" => "90",
               "unit" => "ms"
             })

    assert Schema.get(own, ["scales", "duration", "fast"]).values == [{"value", "90ms"}]

    # The name of an inherited entry cannot change.
    assert {:error, :inherited_name} =
             Inherit.set(inherit, ["roles", neutral, "name"], %{"value" => "gray"})
  end

  test "reset/2 drops an override; remove/2 removes from the effective design",
       %{inherit: inherit} do
    primary = index(inherit.effective, ["roles"], "primary")
    neutral = index(inherit.effective, ["roles"], "neutral")
    brand = index(inherit.effective, ["roles"], "brand")

    assert {:ok, own} = Inherit.reset(inherit, ["prefix"])
    refute List.keymember?(own.values, "prefix", 0)

    assert {:ok, own} = Inherit.reset(inherit, ["roles", primary])
    assert Enum.map(own["roles"], & &1["name"]) == ["brand"]

    # An own entry is deleted; a list that becomes empty goes too, so it does
    # not replace the base's list.
    {:ok, own} = Inherit.remove(inherit, ["roles", brand])
    inherit2 = Inherit.new(own, %{data: inherit.base, from: inherit.from})

    {:ok, own} =
      Inherit.reset(inherit2, ["roles", index(inherit2.effective, ["roles"], "primary")])

    refute List.keymember?(own.values, "roles", 0)

    # An inherited key is removed with null; an inherited named entry cannot be.
    assert {:ok, own} = Inherit.remove(inherit, ["icons", "plus"])
    assert List.keyfind(own["icons"].values, "plus", 0) == {"plus", nil}
    assert {:error, :inherited_item} = Inherit.remove(inherit, ["roles", neutral])
  end

  test "add/3 and move/4 in an extension", %{inherit: inherit} do
    assert {:ok, own} = Inherit.add(inherit, ["roles"], nil)
    assert [_, _, %{values: [{"name", "role_1"} | _]}] = own["roles"]

    assert {:ok, own} = Inherit.add(inherit, ["intents"], nil)
    assert [%{values: [{"name", "intent_1"} | _]}] = own["intents"]

    assert {:error, :inherited_order} = Inherit.move(inherit, ["roles"], 0, 1)
  end

  test "a draft with extends builds from the merged design", %{own: own, design_file: file} do
    assert {:ok, view} = Design.build(own, file)
    assert view.prefix == "app"
    assert Enum.map(view.roles, & &1.name) == [:neutral, :primary, :danger, :brand]
  end
end
