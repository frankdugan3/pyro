defmodule Pyro.Dsl.DeclarationsTest do
  # `list_value`, `navigation`, `lanes`, `range` and `measure`: what a
  # component declares for template extensions, in its IR, its accessors
  # and the manifest, and the errors when a name is unknown.
  use ExUnit.Case, async: true

  alias Pyro.Component.Info

  @design Path.expand("../../support/design.json", __DIR__)

  setup {Pyro.Test.DslError, :expect_tagged_code}

  @body """
      prop :rows, {:list, {:map, [id: :string, selected: :boolean]}}, default: [], doc: "Rows."
      prop :page, :integer, default: 1, doc: "The page."
      prop :page_size, :integer, default: 20, doc: "The page size."
      prop :page_count, :integer, default: 1, doc: "The pages."
      prop :href, :string, doc: "The URL."
      prop :range, :string, doc: "The range."
      prop :zoom, :string, doc: "The scale."
      prop :day, :string, doc: "The day."
      prop :lanes, {:list, {:map, [id: :string]}}, default: [], doc: "The lanes."
      prop :swimlanes, {:list, {:map, [id: :string]}}, default: [], doc: "The rows."
      prop :row_options, {:list, {:map, [value: :string]}}, default: [], doc: "The rows to add."
      prop :value, :integer, default: 0, doc: "The value."
      prop :unit, :string, doc: "The unit."

      slot :col, entry: [id: :string, sort: {:optional, :string}], doc: "A column."

      event :sort, doc: "Sorts."
      event :pick, doc: "Picks a page."
      event :next, doc: "The next page."
      event :toggle, doc: "Toggles a row."
      event :go, doc: "Goes."
      event :move, doc: "Moves."
      event :span, doc: "Asks for a range."
      event :add_row, doc: "Adds a row."
      event :row_search, doc: "Searches a row to add."
  """

  defp compile(declarations) do
    module = Module.concat(__MODULE__, "C#{System.unique_integer([:positive])}")

    Code.compile_string("""
    defmodule #{inspect(module)} do
      use Pyro.Component, design: #{inspect(@design)}

      component :c do
        description "C."
        guide "C."
    #{@body}
    #{declarations}

        template ~PYRO[<p>{page}<span :for={c <- col} :key={c.id}><:slot name="col" entry={c} /></span></p>]
      end
    end
    """)

    module
  end

  defp error(declarations) do
    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      result =
        try do
          compile(declarations)
          flunk("expected a DSL error")
        rescue
          e in Spark.Error.DslError -> Pyro.Test.DslError.assert_tagged_code(e)
        end

      send(self(), {:result, result})
    end)

    receive do
      {:result, result} -> result
    end
  end

  test "are in the IR, the accessors and the manifest" do
    module =
      compile("""
          list_value :sort, slot: :col, fields: [:sort], event: :sort
          list_value :selection, prop: :rows, fields: [:selected], event: :toggle
          list_value :page, prop: :page, size: :page_size, total: :page_count, event: :pick, events: [:next]
          navigation prop: :href
          lanes :lanes, event: :move, rows: :swimlanes, add_row: :add_row, row_search: :row_search, row_options: :row_options
          range :range, event: :span, period: :zoom, date: :day
          measure :value, by: :unit
      """)

    assert %Pyro.IR.ListValue{slot: :col, fields: [:sort], event: :sort} =
             Info.list_value(module, :sort)

    assert %Pyro.IR.ListValue{size: :page_size, total: :page_count, events: [:next]} =
             Info.list_value(module, :page)

    assert Enum.map(Info.list_values(module), & &1.name) == [:sort, :selection, :page]
    assert Info.navigation(module) == %Pyro.IR.Navigation{prop: :href}

    assert Info.lanes(module) == [
             %Pyro.IR.Lanes{
               name: :lanes,
               event: :move,
               rows: :swimlanes,
               add_row: :add_row,
               row_search: :row_search,
               row_options: :row_options
             }
           ]

    assert Info.ranges(module) == [
             %Pyro.IR.Range{name: :range, event: :span, period: :zoom, date: :day}
           ]

    assert Info.measures(module) == [%Pyro.IR.Measure{name: :value, by: :unit}]

    ir = Info.ir(module)
    design = Pyro.Design.load!(@design)

    lib = %Pyro.IR.Library{
      module: Pyro.Exemplars,
      prefix: design.prefix,
      design: design,
      components: [ir]
    }

    decoded = lib |> Pyro.Manifest.json() |> IO.iodata_to_binary() |> Pyro.Manifest.decode!()
    [c] = decoded.components

    assert c.list_values == ir.list_values
    assert c.navigation == ir.navigation
    assert c.lanes == ir.lanes
    assert c.ranges == ir.ranges
    assert c.measures == ir.measures
  end

  @tag dsl_error: :invalid_declaration
  test "an unknown prop, slot, field or event is an error with a suggestion" do
    e = error("    list_value :sort, slot: :col, fields: [:sortt], event: :sort")
    assert e.message =~ "names the field :sortt"
    assert e.message =~ ":sort"

    e = error("    navigation prop: :hreff")
    assert e.message =~ "names :hreff as a prop"
    assert e.message =~ ":href"

    e = error("    range :range, event: :spann")
    assert e.message =~ "names :spann as a event"
  end

  @tag dsl_error: :invalid_declaration
  test "a list value names where it is, once" do
    e = error("    list_value :sort")
    assert e.message =~ "names no prop, slot or event"

    e = error("    list_value :sort, prop: :rows, slot: :col")
    assert e.message =~ "both a prop and a slot"

    e = error("    list_value :sort, event: :sort\n    list_value :sort, event: :pick")
    assert e.message =~ "declared twice"
  end

  @tag dsl_error: :invalid_declaration
  test "navigation names a prop or an event, once" do
    e = error("    navigation []")
    assert e.message =~ "neither a `prop:` nor an `event:`"

    e = error("    navigation prop: :href\n    navigation event: :go")
    assert e.message =~ "declared twice"
  end
end
