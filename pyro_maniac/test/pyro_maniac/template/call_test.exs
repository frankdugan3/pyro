defmodule PyroManiac.Template.CallTest do
  # `:pm-call` (`PyroManiac.Template.Ash.Call`): a generic action's result
  # bound in the template, with its Solid lowering.
  use ExUnit.Case, async: true

  alias Pyro.Template.{Parser, Types}
  alias PyroManiac.Template.Ash
  # The templates name `Brew.Batch`: `parse/1` takes this module's aliases.
  alias PyroManiac.Fixtures.Brew, warn: false

  @ext [Ash]

  defp check(source) do
    {:ok, nodes} = Parser.parse(source, extensions: @ext, env: __ENV__)
    component = &if(Pyro.Component.component?(&1), do: Pyro.Component.Info.ir(&1))
    Types.check(nodes, Types.standalone_env(extensions: @ext, component: component))
  end

  defp messages(source) do
    {_nodes, errors} = check(source)
    Enum.map(errors, & &1.message)
  end

  defp tsx(source) do
    {nodes, errors} = check(source)
    assert Enum.map(errors, & &1.message) == []
    out = Pyro.Emitter.Solid.template_tsx(nodes, extensions: @ext)
    Enum.join(out.imports ++ out.setup ++ [out.jsx], "\n")
  end

  test "`:pm-call` binds a generic action's result in the whole template" do
    tsx =
      tsx(~S"""
      <div :pm-call="stats <- Brew.Batch.stats(days: 7)">
        <span :if={stats != nil}>{stats.late}</span>
      </div>
      """)

    assert tsx =~ ~s|import { createCall as pyroCreateCall } from "pyro-maniac-solid";|
    # The value is typed by the action's `returns`.
    assert tsx =~
             ~r/const callL1C\d+ = pyroCreateCall<\{ late: number; volume\?: number; byStage\?: \{ stage\?: string; n\?: number \}\[\] \}>\(\{/

    assert tsx =~ ~s|action: "batchStats"|
    assert tsx =~ ~s|resource: "PyroManiac.Fixtures.Brew.Batch"|
    assert tsx =~ ~s|fields: ["late","volume",{"byStage":["stage","n"]}]|
    assert tsx =~ "input: () => ({ days: 7 })"
    assert tsx =~ "realtime: true"
    assert tsx =~ ~r/const callL1C\d+Value = \(\) => callL1C\d+\.data\(\);/
    assert tsx =~ ~r/callL1C\d+Value\(\)/
  end

  test "a scalar result takes no fields" do
    tsx =
      tsx(~S"""
      <span :pm-call="n <- Brew.Batch.late_count">{n}</span>
      """)

    refute tsx =~ "fields:"
  end

  test "`:pm-call` names an exposed generic action whose result a template reads" do
    assert [msg] = messages(~S|<div :pm-call="n <- Brew.Batch.read" />|)
    assert msg =~ "`read` of Batch is a read action; `:pm-call` runs a generic action"

    assert [msg] = messages(~S|<div :pm-call="n <- Brew.Batch.touch" />|)
    assert msg =~ "`touch` of Batch returns nothing"

    assert [msg] = messages(~S|<div :pm-call="n <- Brew.Batch.stats" />|)
    assert msg =~ "needs its argument `days`"

    assert {:error, [%{message: msg}]} =
             Parser.parse(~S|<div :pm-call="n <- Brew.Batch.stats(days: 1) where late == 1" />|,
               extensions: @ext,
               env: __ENV__
             )

    assert msg =~ "`:pm-call` names a generic action alone"
  end

  test "the name has the result's type" do
    assert [msg] =
             messages(~S"""
             <div :pm-call="stats <- Brew.Batch.stats(days: 7)">{stats.nope}</div>
             """)

    assert msg =~ "nope"
  end
end
