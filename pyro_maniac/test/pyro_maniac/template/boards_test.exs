defmodule PyroManiac.Template.BoardsTest do
  # `:range` with `:group`, and `run(...)` in an `:on-*`
  # (`PyroManiac.Template.Ash.Boards`), with their Solid lowering.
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

  test "`:range` keeps the day that the `range` declaration names (`date:`)" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Agenda :read="b <- Brew.Batch.read" :range={:brew_date} />
      """)

    assert tsx =~ ~s|"date":"day"|
    assert tsx =~ ~s|"window":false|
    assert tsx =~ ~r/day=\{readL1C\d+\.view\("day"\)\}/
    assert tsx =~ ~r/onDayChange=\{readL1C\d+\.onView\("day", "day"\)\}/
  end

  test "`:group` fills the groups of an enum, and the rows' group" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :range={{:brew_date, :package_date}}
        :group={:stage} />
      """)

    assert tsx =~
             ~s|group: {"dynamic":false,"field":"stage","relationship":null,"values":[{"id":"planned","label":"Planned"}|

    assert tsx =~ ~r/groups=\{readL1C\d+\.groups\(\)\}/
    assert tsx =~ ~r/collapsed=\{readL1C\d+\.collapsed\(\)\}/
    assert tsx =~ ~r/onGroupToggle=\{readL1C\d+\.onGroupToggle\(\)\}/
    assert tsx =~ ~s|"stage"|
  end

  test "`:group` by a belongs_to names each group by its record's label" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :range={:brew_date} :group={:brewer} />
      """)

    assert tsx =~
             ~s|group: {"dynamic":true,"field":"brewerId","relationship":"brewer","values":[]}|

    assert tsx =~ ~s|{ brewer: [|
  end

  test "`:group` takes an enum or a belongs_to, beside a `:range`" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :range={:brew_date} :group={:notes} />
             """)

    assert msg =~
             "`notes` of Batch is a string; `:group` takes an enum attribute or a `belongs_to`."

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :group={:stage} />
             """)

    assert msg =~ "add `:range` to the component"
  end

  test "`run(...)` in an `:on-*` runs an action on the record of the detail, with or without a `:range`" do
    for range <- [~S( :range={:brew_date}), ""] do
      tsx =
        tsx("""
        <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read"#{range}
          :on-move={run(update(detail(:id)), brew_date: detail(:start), notes: "moved")} />
        """)

      assert tsx =~ ~r/import \{ [^}]*createAction[^}]* \} from "pyro-maniac-solid";/
      assert tsx =~ ~r/const runOnMoveL2C\d+ = createAction\(\{/
      assert tsx =~ ~s|action: "update"|

      assert tsx =~
               ~r/onMove=\{runOnMoveL2C\d+\.fromDetail\("id", \{ brewDate: "start" \}, \{ notes: "moved" \}\)\}/
    end
  end

  test "`run(...)` in an `:on-*` needs a `:read`, a detail with the id, and an input of the action" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :on-move={run(update(detail(:id)))} />
             """)

    assert msg =~ "`run(...)` in `:on-move` works on the records of a `:read`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :on-move={run(update(detail(:nope)))} />
             """)

    assert msg =~ "The event's detail has no `nope`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read"
               :on-move={run(update(detail(:id)), volume_l: detail(:start))} />
             """)

    assert msg =~ "takes no input `volume_l`"
  end

  test "`:workflow` fills the steps of a family with a `value` and a `status`" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :workflow={1} />
             """)

    assert msg =~ "`:workflow` fills the steps of a Steps; Chart has no member"
  end

  test "`:rows` splits the lanes of a board; `:reorder` moves the items of a tree" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :rows={:brewer} />
             """)

    assert msg =~ "Chart declares no `lanes`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :read="b <- Brew.Batch.read" :reorder />
             """)

    assert msg =~ "Batch needs `PyroManiac.Ordering` with a `parent`"
  end
end
