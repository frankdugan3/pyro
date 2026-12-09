defmodule PyroManiac.Template.GroupedTest do
  # Grouped numbers, export and import (`PyroManiac.Template.Ash.Grouped`),
  # with their Solid lowering.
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

  test "`:pm-aggregate` fills a metric's measure with one call of the aggregate action" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Number label="Volume" :pm-aggregate="v <- sum volume_l of Brew.Batch.read where stage == :brewing" />
      """)

    assert tsx =~
             ~r/import \{ createAggregate as pyroCreateAggregate, allOf as pyroAllOf \} from "pyro-maniac-solid";/

    assert tsx =~ ~r/const aggregateL1C\d+ = pyroCreateAggregate\(\{/
    assert tsx =~ ~s|action: "aggregateReadBatches"|
    assert tsx =~ ~s|"kind":"sum"|
    assert tsx =~ ~s|"field":"volume_l"|
    assert tsx =~ ~s|filter: () => pyroAllOf([{ stage: { eq: "brewing" } }])|
    assert tsx =~ "realtime: true"
    assert tsx =~ ~r/value=\{aggregateL1C\d+\.value\("value"\)\}/
    assert tsx =~ ~r/loading=\{aggregateL1C\d+\.busy\(\)\}/
  end

  test "`count of` needs no field; a sum needs a number that the read loads" do
    assert tsx(~S"""
           <PyroManiac.Fixtures.Number label="Late" :pm-aggregate="n <- count of Brew.Batch.late" />
           """) =~ ~s|"kind":"count"|

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Number label="V" :pm-aggregate="v <- sum notes of Brew.Batch.read" />
             """)

    assert msg =~ "`sum` takes a number; `notes` is a string."

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="V" :pm-aggregate="v <- count of Brew.Batch.read" />
             """)

    assert msg =~ "Bars shows a measure by groups"
  end

  test "a chart's `:pm-read` is a measure by a field" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Bars label="By stage" :pm-read="b <- Brew.Batch.read" by={:stage} measure={sum(:volume_l)} />
      """)

    assert tsx =~ ~r/const groupedL1C\d+ = pyroCreateAggregate\(\{/
    assert tsx =~ ~s|"rows":"stage"|
    assert tsx =~ ~r/data=\{groupedL1C\d+\.series\("value"\)\}/
    refute tsx =~ "createRead"

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="By" :pm-read="b <- Brew.Batch.read" by={:notes} measure={count()} />
             """)

    assert msg =~ "`notes` of Batch cannot group"
  end

  test "a pivot's `:pm-read` groups by rows and columns" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Pivot label="Volume" :pm-read="b <- Brew.Batch.read" rows={:brewer} columns={:stage} measure={count()} />
      """)

    assert tsx =~ ~s|"columns":"stage"|
    assert tsx =~ ~s|"rows":"brewer"|
    assert tsx =~ ~r/rowHeaders=\{groupedL1C\d+\.rowHeaders\("value"\)\}/
    assert tsx =~ ~r/cells=\{groupedL1C\d+\.cells\("value"\)\}/
    assert tsx =~ ~r/total=\{groupedL1C\d+\.value\("value"\)\}/
  end

  test "a chart's rows may be the weeks or months of a date, which fill its `period`" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Lines label="Volume" :pm-read="b <- Brew.Batch.read" by={week(:brew_date, 8)} series={:stage} measure={sum(:volume_l)} />
      """)

    assert tsx =~ ~s|"period":"week","periods":8|
    assert tsx =~ ~s|"rows":"brew_date"|
    assert tsx =~ ~s|"columns":"stage"|
    assert tsx =~ ~s|period={"week"}|
    assert tsx =~ ~r/columnHeaders=\{groupedL1C\d+\.columnHeaders\("value"\)\}/

    assert tsx(~S"""
           <PyroManiac.Fixtures.Bars label="V" :pm-read="b <- Brew.Batch.read" by={month(:brew_date)} measure={count()} />
           """) =~ ~s|"period":"month","periods":12|

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="V" :pm-read="b <- Brew.Batch.read" by={week(:stage)} measure={count()} />
             """)

    assert msg =~ "`stage` of Batch is not a date or a date-time"

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="V" :pm-read="b <- Brew.Batch.read" by={week(:brew_date, 99)} measure={count()} />
             """)

    assert msg =~ "takes 1 to 50 periods"
  end

  test "a count or a sum starts a chart's value axis at 0; other measures fit the data" do
    assert tsx(~S"""
           <PyroManiac.Fixtures.Lines label="Volume" :pm-read="b <- Brew.Batch.read" by={week(:brew_date)} measure={sum(:volume_l)} />
           """) =~ "zero={true}"

    assert tsx(~S"""
           <PyroManiac.Fixtures.Lines label="Batches" :pm-read="b <- Brew.Batch.read" by={week(:brew_date)} measure={count()} />
           """) =~ "zero={true}"

    refute tsx(~S"""
           <PyroManiac.Fixtures.Lines label="Volume" :pm-read="b <- Brew.Batch.read" by={week(:brew_date)} measure={[min(:volume_l), max(:volume_l)]} />
           """) =~ "zero="

    refute tsx(~S"""
           <PyroManiac.Fixtures.Lines label="Volume" :pm-read="b <- Brew.Batch.read" by={week(:brew_date)} measure={avg(:volume_l)} />
           """) =~ "zero="
  end

  test "a chart of series without `series` takes a list of measures, one series each" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Lines label="Volume" :pm-read="b <- Brew.Batch.read" by={week(:brew_date)} measure={[min(:volume_l), max(:volume_l)]} />
      """)

    assert tsx =~ ~s|"kind":"min","name":"value_0"|
    assert tsx =~ ~s|"kind":"max","name":"value_1"|

    assert tsx =~
             ~r/columnHeaders=\{groupedL1C\d+\.measureHeaders\(\["value_0", "value_1"\], \[pyroManiacT\("Lowest"\), pyroManiacT\("Highest"\)\]\)\}/

    assert tsx =~ ~r/cells=\{groupedL1C\d+\.measureCells\(\["value_0", "value_1"\]\)\}/

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="V" :pm-read="b <- Brew.Batch.read" by={:stage} measure={[min(:volume_l)]} />
             """)

    assert msg =~ "A list of measures is for a chart of series"
  end

  test "a chart's `:pm-to` links each point to the list filtered by its group" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Bars label="By stage" :pm-read="b <- Brew.Batch.read" by={:stage} measure={count()} :pm-to="PyroManiac.Fixtures.AppBatchList with f" />
      """)

    assert [_, link] = Regex.run(~r/data=\{groupedL1C\d+\.series\("value", (".*")\)\}$/m, tsx)
    link = link |> Jason.decode!() |> Jason.decode!()
    assert link["skip"] == [[""], []]
    spec = Jason.decode!(link["href"])
    assert spec["route"] == "/batch-list"
    assert spec["with"] == [["f", "stage", "eq", %{"$" => 0}]]

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="V" :pm-read="b <- Brew.Batch.read" by={:stage} measure={count()} :pm-to="PyroManiac.Fixtures.AppBatchList" />
             """)

    assert msg =~ "A chart's `:pm-to` names the target and the `:pm-bind` name of its FilterBar"

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="V" :pm-read="b <- Brew.Batch.read" by={:stage} measure={count()} :pm-to="PyroManiac.Fixtures.AppBatchList with g" />
             """)

    assert msg =~ "`g` is not one"
  end

  test "`:pm-search-counts` counts each quick search of a FilterBar over the read that takes it" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Filter :pm-bind="f" :pm-search-counts>
        <:search name="late" label="Late" :pm-where="late? == true" />
        <:search name="number" label="Number" :pm-where="contains(batch_number, {input})" />
      </PyroManiac.Fixtures.Filter>
      <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.read where {f}">
        <:row :let={b}>{b.batch_number}</:row>
      </PyroManiac.Fixtures.Table>
      """)

    assert tsx =~ ~r/const searchCountsL1C\d+ = pyroCreateAggregate\(\{/

    assert tsx =~
             ~s|measures: () => [{ name: "late", kind: "count", filter: f.searchFilter("late") ?? null }]|

    assert tsx =~ "filter: () => f.filter()"
    assert tsx =~ ~r/count: searchCountsL1C\d+\.value\("late"\)/
    refute tsx =~ ~s|name: "number", kind|

    error =
      assert_raise Spark.Error.DslError, fn ->
        tsx(~S"""
        <PyroManiac.Fixtures.Filter :pm-bind="f" :pm-search-counts>
          <:search name="late" label="Late" :pm-where="late? == true" />
        </PyroManiac.Fixtures.Filter>
        <PyroManiac.Fixtures.Table :pm-read="batches <- Brew.Batch.list where {f}">
          <:row :let={b}>{b.batch_number}</:row>
        </PyroManiac.Fixtures.Table>
        """)
      end

    # The error names the read, its resource and the line to add.
    message = Exception.message(error)
    assert message =~ "the aggregate action of `list` of Batch"
    assert message =~ "`expose :list do aggregate? true end`"
  end

  test "a column's `summary` and the table's `:pm-group` read the aggregate of the read" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.GroupTable :pm-read="b <- Brew.Batch.read" :pm-group={:stage}>
        <:col :pm-column={:batch_number} />
        <:col :pm-column={:volume_l} summary={:sum} />
      </PyroManiac.Fixtures.GroupTable>
      """)

    assert tsx =~ ~s|group: {"dynamic":false,"field":"stage"|
    assert tsx =~ ~s|sort: () => pyroSortInput(["stage"])|
    assert tsx =~ ~r/const groupedL1C\d+ = pyroCreateAggregate\(\{/
    assert tsx =~ ~r/filter: \(\) => readL1C\d+\.filter\(\)/
    assert tsx =~ ~s|"name":"summary_volume_l"|
    assert tsx =~ ~s|"name":"group_count"|
    assert tsx =~ ~s|"name":"group_volume_l"|
    assert tsx =~ ~r/summary: groupedL1C\d+\.text\("summary_volume_l"\)/
    assert tsx =~ ~r/groups=\{groupedL1C\d+\.tableGroups\(readL1C\d+\)\}/
    assert tsx =~ ~r/collapsed=\{readL1C\d+\.collapsed\(\)\}/
  end

  test "a summary takes a measure of a number" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.GroupTable :pm-read="b <- Brew.Batch.read">
               <:col :pm-column={:batch_number} summary={:avg} />
             </PyroManiac.Fixtures.GroupTable>
             """)

    assert msg =~ "`avg` takes a number"
  end

  test "`export(read, format)` downloads the read's records with its columns" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.GroupTable :pm-read="batches <- Brew.Batch.read">
        <:col :pm-column={:batch_number} label="Batch" />
      </PyroManiac.Fixtures.GroupTable>
      <PyroManiac.Fixtures.Button :pm-run={export(batches, :csv)}>CSV</PyroManiac.Fixtures.Button>
      """)

    assert tsx =~ ~r/const runL4C\d+ = pyroCreateExport\(\{/
    assert tsx =~ ~s|action: "exportReadBatches"|
    assert tsx =~ ~s|format: "csv"|
    assert tsx =~ ~s|columns: [{"field":"batch_number","label":"Batch"}]|
    assert tsx =~ ~r/onClick=\{runL4C\d+\.handler\(\)\}/
    assert tsx =~ ~r/busy=\{runL4C\d+\.busy\(\)\}/
  end

  test "`:pm-aggregate` binds its name as a number in the whole template" do
    tsx =
      tsx(~S"""
      <p :pm-aggregate="n <- count of Brew.Batch.late">{n}</p>
      <p :if={n > 0}>Late</p>
      <PyroManiac.Fixtures.Number label="Late" :pm-aggregate="late <- count of Brew.Batch.late" />
      <p>{late}</p>
      """)

    assert tsx =~
             ~r/const aggregateL1C\d+Value = \(\) => Math\.round\(aggregateL1C\d+\.value\("value"\) \?\? 0\);/

    assert tsx =~ ~r/\{aggregateL1C\d+Value\(\)\}/
    assert tsx =~ ~r/aggregateL1C\d+Value\(\) > 0/
    assert tsx =~ ~r/\{aggregateL3C\d+Value\(\)\}/

    assert [msg] = messages(~S|<p :pm-aggregate="n <- count of Brew.Batch.late">{n.x}</p>|)
    assert msg =~ "n"
  end

  test "`:pm-compare-to` measures another read in the same call and fills `previous`" do
    tsx =
      tsx(~S"""
      <PyroManiac.Fixtures.Number label="Late" :pm-aggregate="n <- count of Brew.Batch.read" :pm-compare-to={Brew.Batch.late} />
      """)

    assert tsx =~
             ~s|{"columns":null,"field":null,"kind":"count","name":"previous","read":"late","rows":null}|

    assert tsx =~ ~r/previous=\{aggregateL1C\d+\.value\("previous"\)\}/

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Number label="L" :pm-aggregate="n <- count of Brew.Batch.read" :pm-compare-to={Brew.Batch.list} />
             """)

    assert msg =~ "`list` of Batch is not open to grouped numbers. Add `aggregate? true`"

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="L" :pm-compare-to={Brew.Batch.late} />
             """)

    assert msg =~ "`:pm-compare-to` names the previous period of an `:pm-aggregate`"
  end

  test "grouped numbers need a read exposed with `aggregate? true`" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Number label="N" :pm-aggregate="n <- count of Brew.Batch.list" />
             """)

    assert msg =~ "`list` of Batch is not open to grouped numbers"
    assert msg =~ "`expose :list, aggregate?: true`"

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="By" :pm-read="b <- Brew.Batch.list" by={:stage} measure={count()} />
             """)

    assert msg =~ "`list` of Batch is not open to grouped numbers"
  end

  test "the caps of grouped numbers are compile errors that point to a generic action" do
    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Bars label="By" :pm-read="b <- Brew.Batch.read" by={:lot} measure={count()} />
             """)

    assert msg =~ "`lot` of Batch has 60 values, more than the 50 groups of a field"
    assert msg =~ "a generic action of the app instead, bound with `:pm-call`"

    assert [msg | _] =
             messages(~S"""
             <PyroManiac.Fixtures.Pivot label="P" :pm-read="b <- Brew.Batch.read" rows={:brewer} columns={:recipe} measure={count()} />
             """)

    assert msg =~ "take up to 2809 values in one call, more than the 500"
  end

  test "an export needs a read exposed with `export? true`" do
    error =
      assert_raise Spark.Error.DslError, fn ->
        tsx(~S"""
        <PyroManiac.Fixtures.GroupTable :pm-read="batches <- Brew.Batch.list">
          <:col :pm-column={:batch_number} label="Batch" />
        </PyroManiac.Fixtures.GroupTable>
        <PyroManiac.Fixtures.Button :pm-run={export(batches, :csv)}>CSV</PyroManiac.Fixtures.Button>
        """)
      end

    assert Exception.message(error) =~ "add `export? true` to its `expose`"
  end

  test "`import(action, read)` needs a create open to imports" do
    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.GroupTable :pm-read="batches <- Brew.Batch.read" />
             <PyroManiac.Fixtures.Button :pm-run={import(create, batches)}>Import</PyroManiac.Fixtures.Button>
             """)

    assert msg =~ "is not open to imports. Add `expose :create, import?: true`."

    assert [msg] =
             messages(~S"""
             <PyroManiac.Fixtures.Button :pm-run={export(nope, :csv)}>CSV</PyroManiac.Fixtures.Button>
             """)

    assert msg =~ "`nope` is not a read of the template"
  end
end
