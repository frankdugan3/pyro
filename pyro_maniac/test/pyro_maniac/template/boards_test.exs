defmodule PyroManiac.Template.BoardsTest do
  # `:pm-visible-range` with `:pm-group`, and `pm_run(...)` in an `:on-*`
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

  test "`:pm-visible-range` keeps the day that the `range` declaration names (`date:`)" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Agenda :pm-read="b <- Brew.Batch.read" :pm-visible-range={:brew_date} />
      """)

    assert tsx =~ ~s|"date":"day"|
    assert tsx =~ ~s|"window":false|
    assert tsx =~ ~r/day=\{readL1C\d+\.view\("day"\)\}/
    assert tsx =~ ~r/onDayChange=\{readL1C\d+\.onView\("day", "day"\)\}/
  end

  test "`:pm-visible-range` names the fields that are date-times" do
    assert tsx(~S"""
           <PyroManiac.Fixtures.Agenda :pm-read="t <- Brew.QualityTest.read" :pm-visible-range={:tested_at} />
           """) =~ ~s|"datetimes":["testedAt"]|

    refute tsx(~S"""
           <PyroManiac.Fixtures.Agenda :pm-read="b <- Brew.Batch.read" :pm-visible-range={:brew_date} />
           """) =~ "datetimes"
  end

  test "`:pm-group` fills the groups of an enum, and the rows' group" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-visible-range={{:brew_date, :package_date}}
        :pm-group={:stage} />
      """)

    assert tsx =~
             ~s|group: {"dynamic":false,"field":"stage","relationship":null,"values":[{"id":"planned","label":"Planned"}|

    assert tsx =~ ~r/groups=\{readL1C\d+\.groups\(\)\}/
    assert tsx =~ ~r/collapsed=\{readL1C\d+\.collapsed\(\)\}/
    assert tsx =~ ~r/onGroupToggle=\{readL1C\d+\.onGroupToggle\(\)\}/
    assert tsx =~ ~s|"stage"|
  end

  test "`:pm-group` by a belongs_to names each group by its record's label" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-visible-range={:brew_date} :pm-group={:brewer} />
      """)

    assert tsx =~
             ~s|group: {"dynamic":true,"field":"brewerId","relationship":"brewer","values":[]}|

    assert tsx =~ ~s|{ brewer: [|
  end

  test "`:pm-group` takes an enum or a belongs_to, beside a `:pm-visible-range`" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-visible-range={:brew_date} :pm-group={:notes} />
             """)

    assert msg =~
             "`notes` of Batch is a string; `:pm-group` takes an enum attribute or a `belongs_to`."

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-group={:stage} />
             """)

    assert msg =~ "add `:pm-visible-range` to the component"
  end

  test "`pm_run(...)` in an `:on-*` runs an action on the record of the detail, with or without a `:pm-visible-range`" do
    for range <- [~S( :pm-visible-range={:brew_date}), ""] do
      tsx =
        tsx("""
        <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read"#{range}
          :on-move={pm_run(update(detail(:id)), brew_date: detail(:start), notes: "moved")} />
        """)

      assert tsx =~ ~r/import \{ [^}]*createAction[^}]* \} from "pyro-maniac-solid";/
      assert tsx =~ ~r/const runOnMoveL2C\d+ = pyroCreateAction\(\{/
      assert tsx =~ ~s|action: "update"|

      assert tsx =~
               ~r/onMove=\{runOnMoveL2C\d+\.fromDetail\("id", \{ brewDate: "start" \}, \{ notes: "moved" \}\)\}/
    end
  end

  test "a `:pm-visible-range` whose move runs an update shows the drags of other users on its edit topic" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-visible-range={:brew_date}
        :on-move={pm_run(update(detail(:id)), brew_date: detail(:start))} />
      """)

    assert tsx =~ ~r/"presence":\{"action":"update","channel":"[^"]+"\}/
    assert tsx =~ "presence={true}"
    assert tsx =~ ~r/moving=\{readL1C\d+\.movingItems\(\)\}/
    assert tsx =~ ~r/remoteDrops=\{readL1C\d+\.itemDrops\(\)\}/
    assert tsx =~ ~r/onPickUp=\{readL1C\d+\.onPickUpItem\(\)\}/
    assert tsx =~ ~r/onPutDown=\{readL1C\d+\.onPutDownItem\(\)\}/
    assert tsx =~ ~r/onDropTarget=\{readL1C\d+\.onItemDropTarget\(\)\}/

    # Without a move that runs an action, no presence.
    refute tsx(~S"""
           <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-visible-range={:brew_date} />
           """) =~ "movingItems"
  end

  test "`pm_run(...)` in an `:on-*` is optimistic: what it sets, its version, the read of a conflict" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-visible-range={{:brew_date, :package_date}}
        :on-move={pm_run(reschedule(detail(:id)), brew_date: detail(:start), finish: detail(:end))} />
      """)

    assert tsx =~ ~s|  version: "version",|
    assert tsx =~ ~s|  read: "listBatches",|

    # An argument named like an attribute, one that takes the detail's `end`
    # (the `:pm-visible-range`'s end field), a fixed value.
    assert tsx =~
             ~s|  prediction: { inputs: {"brewDate":"brewDate","finish":"packageDate"}, values: {"stage":"planned"}, labels: { "brewDate": pyroManiacT("Brew date"), "packageDate": pyroManiacT("Package date"), "stage": pyroManiacT("Stage") } },|

    assert tsx =~
             ~r/onMove=\{runOnMoveL2C\d+\.fromDetail\("id", \{ brewDate: "start", finish: "end" \}, \{\s*\}\)\}/
  end

  test "`pm_run(...)` in an `:on-*` without a `:pm-visible-range` predicts only the action's own inputs" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read"
        :on-move={pm_run(reschedule(detail(:id)), brew_date: detail(:start), finish: detail(:end))} />
      """)

    assert tsx =~ ~s|  prediction: { inputs: {"brewDate":"brewDate"}, values: {"stage":"planned"}|
  end

  test "`pm_run(...)` in an `:on-*` needs a `:pm-read`, a detail with the id, and an input of the action" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :on-move={pm_run(update(detail(:id)))} />
             """)

    assert msg =~ "`pm_run(...)` in `:on-move` works on the records of a `:pm-read`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :on-move={pm_run(update(detail(:nope)))} />
             """)

    assert msg =~ "The event's detail has no `nope`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read"
               :on-move={pm_run(update(detail(:id)), volume_l: detail(:start))} />
             """)

    assert msg =~ "takes no input `volume_l`"
  end

  test "`:pm-workflow` fills the steps of a family with a `value` and a `status`" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-workflow={1} />
             """)

    assert msg =~ "`:pm-workflow` fills the steps of a Steps; Chart has no member"
  end

  test "`:pm-lanes` reads each lane's first `per_lane` cards with its count, and Load more its next ones" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Lanes :pm-read="t <- Brew.Task.read" :pm-lanes={:stage} />
      """)

    assert tsx =~ ~s|"perLane":10|
    assert tsx =~ ~s|"count":true|
    assert tsx =~ ~r/onLoadMore=\{readL1C\d+\.onLoadMore\(\)\}/
    assert tsx =~ ~r/onMoveCard=\{readL1C\d+\.onMoveCard\(\)\}/
  end

  test "dynamic lanes (a `belongs_to`) read page by page too, with Load more" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Lanes :pm-read="c <- Brew.Chore.read" :pm-lanes={:brewer} />
      """)

    assert tsx =~ ~s|"dynamic":true|
    assert tsx =~ ~s|"field":"brewerId"|
    assert tsx =~ ~s|"perLane":5|
    assert tsx =~ ~s|"count":true|
    assert tsx =~ ~r/onLoadMore=\{readL1C\d+\.onLoadMore\(\)\}/
  end

  # A tree of a `belongs_to` to the same resource, without an Ordering: the
  # read's sort orders the siblings; no rank, no moves.
  test "`:pm-tree` nests the records by a belongs_to of the resource to itself" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Tree :pm-read="cellars <- Brew.Cellar.read sort name" :pm-tree={:parent} />
      """)

    assert tsx =~
             ~s|tree: {"move":null,"parent":"parentId","rank":null,"resource":"PyroManiac.Fixtures.Brew.Cellar"}|

    assert tsx =~ ~s|sort: () => pyroSortInput(["name"])|
    assert tsx =~ ~s|"parentId"|

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Tree :pm-read="cellars <- Brew.Cellar.read" :pm-tree={:keeper} />
             """)

    assert msg =~ "`keeper` of Cellar relates another resource"

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Tree :pm-read="cellars <- Brew.Cellar.read" :pm-tree={:name} />
             """)

    assert msg =~ "Cellar has no relationship `name`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Tree :pm-read="cellars <- Brew.Cellar.read" :pm-tree={:parent} :pm-reorder />
             """)

    assert msg =~ "Tree has no `move` event"
  end

  test "`:pm-swimlanes` splits the lanes of a board; `:pm-reorder` moves the items of a tree" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-swimlanes={:brewer} />
             """)

    assert msg =~ "Chart declares no `lanes`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Chart :pm-read="b <- Brew.Batch.read" :pm-reorder />
             """)

    assert msg =~ "Batch needs `PyroManiac.Ordering` with a `parent`"
  end
end
