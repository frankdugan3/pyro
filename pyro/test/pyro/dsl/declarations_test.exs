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
      prop :editing, :boolean, default: false, doc: "Whether it edits."
      prop :busy, :boolean, default: false, doc: "Whether it saves."
      prop :form_errors, {:list, :string}, default: [], doc: "The form's errors."
      prop :notice, :string, doc: "A notice."
      prop :edit_presence, :boolean, default: false, doc: "Presence."
      prop :card_editors, {:list, {:map, [id: :string, name: :string, initials: :string]}}, default: [], doc: "The editors."
      event :edit, doc: "Edit."
      event :save, doc: "Save."
      event :cancel, doc: "Cancel."
      event :reload, doc: "Reload."
      event :start_edit, doc: "Starts."
      event :stop_edit, doc: "Stops."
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

          editable :editing do
            edit :edit
            save :save
            cancel :cancel
            busy :busy
            errors :form_errors
            notice :notice
            reload :reload

            presence :edit_presence do
              editors :card_editors
              start :start_edit
              stop :stop_edit
            end
          end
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

    assert Info.editable(module) == %Pyro.IR.Editable{
             name: :editing,
             edit: :edit,
             save: :save,
             cancel: :cancel,
             busy: :busy,
             errors: :form_errors,
             notice: :notice,
             reload: :reload,
             presence: %{
               prop: :edit_presence,
               editors: :card_editors,
               start: :start_edit,
               stop: :stop_edit
             }
           }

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
    assert c.editable == ir.editable
  end

  @tag dsl_error: :invalid_declaration
  test "editable reads a boolean mode, sends events without detail, and names its editors" do
    e = error("    editable :page, edit: :edit, save: :save, cancel: :cancel")
    assert e.message =~ "reads :page as `name`, which is not a boolean prop"

    e = error("    editable :editing, edit: :nope, save: :save, cancel: :cancel")
    assert e.message =~ "sends :nope as `edit`, which the component does not declare"

    e = error("    editable :editing, edit: :edit, save: :save, cancel: :cancel, errors: :notice")
    assert e.message =~ "is not a `{:list, :string}` prop"

    e =
      error("""
          editable :editing do
            edit :edit
            save :save
            cancel :cancel

            presence :edit_presence do
              editors :rows
              start :start_edit
              stop :stop_edit
            end
          end
      """)

    assert e.message =~ "reads :rows as `editors`"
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

  @presence_body """
      prop :presence, :boolean, default: false, doc: "Shows other users' drags."
      prop :moving, {:list, {:map, [id: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}}, default: [], doc: "Their items."
      prop :remote_drops, {:list, {:map, [id: :string, start: :string, end: :string, user: {:map, [id: :string, name: :string, initials: :string]}]}}, default: [], doc: "Their drops."
      prop :moving_label, :string, doc: "Moving."
      event :shift, detail: [id: :string, start: :string, end: :string], doc: "Moves an item."
      event :pick_up, detail: [id: :string], doc: "A drag starts."
      event :put_down, detail: [id: :string], doc: "A drag ends."
      event :drop_target, detail: [id: :string, start: {:optional, :string}, end: {:optional, :string}], doc: "A drag's place."
  """

  defp presence_range(presence) do
    """
    #{@presence_body}
        range :range do
          event :span
          period :zoom

          presence :presence do
    #{presence}
          end
        end
    """
  end

  test "a range's presence block is in the IR and the manifest" do
    module =
      compile(
        presence_range("""
              move :shift
              moving :moving
              drops :remote_drops
              pick_up :pick_up
              put_down :put_down
              drop_target :drop_target
              label :moving_label
        """)
      )

    assert [
             %Pyro.IR.Range{
               name: :range,
               event: :span,
               period: :zoom,
               presence: %{
                 prop: :presence,
                 move: :shift,
                 moving: :moving,
                 drops: :remote_drops,
                 pick_up: :pick_up,
                 put_down: :put_down,
                 drop_target: :drop_target,
                 label: :moving_label
               }
             }
           ] = Info.ranges(module)

    ir = Info.ir(module)
    design = Pyro.Design.load!(@design)

    lib = %Pyro.IR.Library{
      module: Pyro.Exemplars,
      prefix: design.prefix,
      design: design,
      components: [ir]
    }

    decoded = lib |> Pyro.Manifest.json() |> IO.iodata_to_binary() |> Pyro.Manifest.decode!()
    assert hd(decoded.components).ranges == ir.ranges
  end

  @tag dsl_error: :invalid_declaration
  test "a range's presence names its move and its props and events of the right types" do
    e =
      error(
        presence_range("""
              moving :moving
              pick_up :pick_up
              put_down :put_down
        """)
      )

    assert e.message =~ "`range :range`'s `presence` needs `move`"

    e =
      error(
        presence_range("""
              move :shift
              moving :moving
              drops :moving
              pick_up :pick_up
              put_down :put_down
        """)
      )

    assert e.message =~ "reads :moving as `drops`"

    e =
      error(
        presence_range("""
              move :pick_up
              moving :moving
              pick_up :pick_up
              put_down :put_down
        """)
      )

    assert e.message =~ "sends :pick_up with the detail `{id, start, end}`"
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
