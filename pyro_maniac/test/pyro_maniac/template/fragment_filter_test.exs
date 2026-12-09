defmodule PyroManiac.Template.FragmentFilterTest do
  # A fragment's arg `{:filter, R}` (`PyroManiac.Template.Ash.Lists`): its
  # read follows the FilterBar whose `:pm-bind` variable the calls pass, whatever
  # its name.
  use ExUnit.Case, async: true

  defp page(as, passed) do
    name = "PyroManiac.Template.FragmentFilterTest.C#{System.unique_integer([:positive])}"

    [{module, _} | _] =
      Code.compile_string(~s'''
      defmodule #{name} do
        use PyroManiac.Fixtures.UI, :component
        alias PyroManiac.Fixtures.Brew.Batch

        component :fragment_filter_probe do
          fragment :late, ~PYRO"""
          <PyroManiac.Fixtures.Box :pm-read="bs <- Batch.read where {f}"><p :for={b <- bs}>{b.batch_number}</p></PyroManiac.Fixtures.Box>
          """, args: [f: {:filter, Batch}]

          template ~PYRO"""
          <div>
            <PyroManiac.Fixtures.Filter :pm-bind="#{as}" />
            <.late f={#{passed}} />
          </div>
          """
        end
      end
      ''')
      |> Enum.reverse()

    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)
    tsx
  end

  test "the arg's name is the `:pm-bind` name" do
    tsx = page("f", "f")
    assert tsx =~ ~S|"batch_number": { client: "batchNumber", kind: "string", |
    assert tsx =~ "filter: () => pyroAllOf([f.filter()])"
  end

  test "an `:pm-bind` variable of another name" do
    tsx = page("late_filter", "late_filter")

    # The FilterBar learns its fields from the fragment's read, which reads its filter.
    assert tsx =~ ~S|"batch_number": { client: "batchNumber", kind: "string", |
    assert tsx =~ "filter: () => pyroAllOf([lateFilter.filter()])"
    assert tsx =~ "{pyroUntrack(() => late({ get f() { return lateFilter.value(); } }))}"
  end
end

defmodule PyroManiac.Template.FragmentArgTypesTest do
  # The type forms of the Ash extension in a fragment's `args`
  # (`PyroManiac.Template.Ash.prop_type/1`): a table's sort and a page follow
  # the `:pm-bind` variables that the calls pass; a form of a module that is no
  # resource, or a type that no extension knows, is a compile error.
  use ExUnit.Case, async: true

  defp compile(body) do
    name = "PyroManiac.Template.FragmentArgTypesTest.C#{System.unique_integer([:positive])}"

    [{module, _} | _] =
      Code.compile_string(~s'''
      defmodule #{name} do
        use PyroManiac.Fixtures.UI, :component
        alias PyroManiac.Fixtures.Brew.Batch

        component :fragment_arg_probe do
          #{body}
        end
      end
      ''')
      |> Enum.reverse()

    module
  end

  test "a fragment takes a table's sort and a page" do
    module =
      compile(~S'''
      fragment :list, ~PYRO"""
      <PyroManiac.Fixtures.Box :pm-read="bs <- Batch.read sort {table.sort} page {pager}"><p :for={b <- bs}>{b.batch_number}</p></PyroManiac.Fixtures.Box>
      """, args: [table: {:table, Batch}, pager: :page]

      template ~PYRO"""
      <div>
        <PyroManiac.Fixtures.Grid :pm-bind="t" :pm-read="rows <- Batch.read sort {t.sort} page {pg}">
          <:col :pm-column={:batch_number} />
        </PyroManiac.Fixtures.Grid>
        <PyroManiac.Fixtures.Pager :pm-bind="pg" />
        <.list table={t} pager={pg} />
      </div>
      """
      ''')

    files = Map.new(Pyro.App.files(PyroManiac.Fixtures.UI, [module]))
    {_, tsx} = Enum.find(files, fn {path, _} -> String.ends_with?(path, "probe.tsx") end)

    assert tsx =~ "sort: () => pyroSortInput([t.sortInput()])"
    assert tsx =~ "page: () => pyroPageOf(pg.value(), true)"
    refute tsx =~ "pyroPageOf(pager"
  end

  test "a form of a module that is no resource" do
    e =
      assert_raise Spark.Error.DslError, fn ->
        compile(~S'''
        fragment :list, ~PYRO"""
        <p>{bs.count}</p>
        """, args: [bs: {:read, String}]

        template ~PYRO"""
        <div />
        """
        ''')
      end

    assert e.message =~ "String is not an Ash resource."
  end

  test "a type that no extension knows lists the forms" do
    e =
      assert_raise Spark.Error.DslError, fn ->
        compile(~S'''
        fragment :list, ~PYRO"""
        <p>x</p>
        """, args: [bs: {:nope, Batch}]

        template ~PYRO"""
        <div />
        """
        ''')
      end

    assert e.message =~ "`{:read, Resource}` (the state of a read"
    assert e.message =~ "`:page` (a Pagination's page"
  end
end
