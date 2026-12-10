defmodule Pyro.Template.AppComponentsTest do
  # What app components need of templates: slot entries with attributes,
  # a slot's `:let` typed from the list that the caller passes, library
  # components by their short names, and the fields that a template reads
  # of a prop.
  use ExUnit.Case, async: true

  alias Pyro.Emitter.LiveView
  alias Pyro.Template.{Parser, Types}

  @row {:map, [id: :string]}

  @table %Pyro.IR.Component{
    module: Acme.Components.Table,
    name: :table,
    root_class: "acme-table",
    open_map: @row,
    props: [%Pyro.IR.Prop{name: :rows, type: {:list, @row}}],
    slots: [
      %Pyro.IR.Slot{
        name: :col,
        arg: @row,
        entry: [id: :string, label: :string, numeric: {:optional, :boolean}]
      },
      %Pyro.IR.Slot{name: :empty}
    ]
  }

  @batch {:map, [id: :string, name: :string, recipe: {:map, [name: :string]}]}

  defp resolve(Table), do: @table
  defp resolve(Acme.Components.Table), do: @table
  defp resolve(_), do: nil

  defp check(source, opts \\ []) do
    {:ok, nodes} = Parser.parse(source)
    opts = Keyword.merge([component: &resolve/1, props: [batches: {:list, @batch}]], opts)
    Types.check(nodes, Types.standalone_env(opts))
  end

  defp messages(source) do
    {_nodes, errors} = check(source)
    Enum.map(errors, & &1.message)
  end

  describe "slot entries" do
    test "take the attributes of the slot's entry, typed" do
      assert {_nodes, []} =
               check(
                 ~S"""
                 <Table rows={batches}>
                   <:col id="name" label="Name" numeric={false}>x</:col>
                   <:col :if={wide} id="id" label={"Id"} numeric />
                 </Table>
                 """,
                 props: [batches: {:list, @batch}, wide: :boolean]
               )
    end

    test "an unknown field is an error with a suggestion" do
      [message] = messages(~S|<Table rows={batches}><:col id="a" label="A" lable="b" /></Table>|)
      assert message =~ "has no field `lable`"
      assert message =~ "Did you mean"
      assert message =~ "`label`"
    end

    test "a wrongly typed field is an error" do
      [message] = messages(~S|<Table rows={batches}><:col id="a" label={1} /></Table>|)
      assert message =~ "label"
      assert message =~ "string"
    end

    test "a missing required field is an error" do
      [message] = messages(~S|<Table rows={batches}><:col id="a" /></Table>|)
      assert message =~ "needs `label=...`"
    end

    test "a slot without entries takes no attributes" do
      [message] = messages(~S|<Table rows={batches}><:empty title="x">-</:empty></Table>|)
      assert message =~ "slot :empty"
      assert message =~ "entry:"
    end

    test "lower to LiveView as the slot tag's attributes" do
      {nodes, []} =
        check(~S"""
        <Table rows={batches}>
          <:col :let={b} id="name" label="Name" numeric>{b.name}</:col>
        </Table>
        """)

      heex = LiveView.template_heex(nodes, component: &resolve/1)

      assert String.replace(heex, ~r/\s+/, " ") =~
               ~s|<:col id="name" label="Name" numeric :let={b} > {b.name} </:col>|
    end
  end

  describe "a slot's :let" do
    # The table's row is an open map: the caller's rows have more fields,
    # which `:let` gets.
    test "gets the element type of the list that the caller passes" do
      assert {_nodes, []} =
               check(~S"""
               <Table rows={batches}>
                 <:col :let={b} id="name" label="Name">{b.name} {b.recipe.name}</:col>
               </Table>
               """)
    end

    test "without the list, it gets the component's own item" do
      [message] =
        messages(~S"""
        <Table>
          <:col :let={b} id="name" label="Name">{b.name}</:col>
        </Table>
        """)

      assert message =~ "name"
    end

    # `Pyro.TestApp.BatchList` passes `SlotArgs`'s items through an
    # extension's directive (`:app-source={batches}`, which `check` turns into
    # `items={batches}`), and reads `b.recipe` through `BatchRow`.
    test "also through an attribute that an extension adds" do
      ir = Pyro.Component.Info.ir(Pyro.TestApp.BatchList)
      assert Pyro.Exemplars.SlotArgs in ir.uses_components
      assert [:recipe, :name] in ir.prop_reads.batches
    end
  end

  describe "short names" do
    @libs [Pyro.TestApp.Library]

    defp parse(source, libraries) do
      Parser.parse(source, libraries: libraries, env: __ENV__)
    end

    test "name a component of the libraries" do
      assert {:ok, [%{module: Pyro.Exemplars.Entries}]} = parse("<Entries />", @libs)
    end

    test "a module or an alias still names a component" do
      assert {:ok, [%{module: Pyro.Exemplars.Entries}]} =
               parse("<Pyro.Exemplars.Entries />", @libs)
    end

    test "a name of no library is an error with a suggestion" do
      assert {:error, [%{message: message}]} = parse("<Entrie />", @libs)
      assert message =~ "is not a component of"
      assert message =~ "Entries"
    end

    test "a name that two libraries have is an error that asks for the module" do
      assert {:error, [%{message: message}]} =
               parse("<Entries />", [Pyro.TestApp.Library, Pyro.TestApp.OtherLibrary])

      assert message =~ "more than one library"
      assert message =~ "Write its module"
    end

    test "the app's components resolve the short names" do
      assert Pyro.Exemplars.Entries in Pyro.Component.Info.ir(Pyro.TestApp.BatchList).uses_components
    end
  end

  describe "manifests" do
    defp manifest(lib) do
      lib
      |> Pyro.Library.Info.ir()
      |> Pyro.Manifest.json()
      |> IO.iodata_to_binary()
      |> Pyro.Manifest.decode!()
    end

    test "keep the reads, and resolve across libraries by module or unique short name" do
      ours = manifest(Pyro.TestApp.Library)
      other = manifest(Pyro.TestApp.OtherLibrary)

      slot_args = Pyro.Component.Info.ir(Pyro.Exemplars.SlotArgs)
      decoded = Enum.find(ours.components, &(&1.module == Pyro.Exemplars.SlotArgs))
      assert decoded.prop_reads == slot_args.prop_reads
      assert decoded.open_map == slot_args.open_map

      resolve = Pyro.Manifest.resolver([ours, other])
      assert %{name: :ex_slot_args} = resolve.(Pyro.Exemplars.SlotArgs)
      assert %{name: :ex_slot_args} = resolve.(SlotArgs)
      assert %{name: :ex_leaf} = resolve.(Leaf)
      assert_raise ArgumentError, ~r/module/, fn -> resolve.(Entries) end
    end
  end

  describe "reads" do
    test "the fields that a template reads of a prop, through loops and slots" do
      {nodes, []} =
        check(~S"""
        <ul>
          <li :for={b <- batches}>{b.name}</li>
        </ul>
        <Table rows={batches}>
          <:col :let={r} id="recipe" label="Recipe">{r.recipe.name}</:col>
        </Table>
        """)

      assert Types.reads(nodes, {:var, :batches}, component: &resolve/1) ==
               [[:name], [:recipe, :name]]
    end

    test "through a loop over `Enum.filter/2` of the list" do
      {nodes, []} =
        check(~S"""
        <ul>
          <li :for={b <- Enum.filter(batches, fn x -> x.id != "" end)}>{b.name}</li>
        </ul>
        """)

      assert Types.reads(nodes, {:var, :batches}, component: &resolve/1) == [[:id], [:name]]
    end

    @test {:map, [id: :string, kind: :string, note: :string]}
    @tested {:map,
             [
               tests: {:optional, {:list, @test}},
               summary: {:optional, {:map, [total: :string, count: :string]}}
             ]}

    defp tested(source), do: check(source, props: [batch: @tested])

    test "through a default of a list: a slot's items and a loop's are the list's" do
      {nodes, []} =
        tested(~S"""
        <Table rows={batch.tests || []}>
          <:col :let={t} id="kind" label="Kind">{t.kind}</:col>
        </Table>
        <p :for={t <- batch.tests || []}>{t.note}</p>
        """)

      # The list handed to the slot is not read whole: the `:let` reads it.
      assert Types.reads(nodes, {:var, :batch}, component: &resolve/1) ==
               [[:tests, :kind], [:tests, :note]]
    end

    test "a list passed to a component that only hands it to its slot, without a `:let`, reads nothing" do
      {nodes, []} = tested(~S"<Table rows={batch.tests || []} />")
      assert Types.reads(nodes, {:var, :batch}, component: &resolve/1) == []
    end

    test "a default that reads a binding is not the value" do
      {nodes, []} =
        check(~S"<p>{(batch.summary || other).total}</p>",
          props: [batch: @tested, other: {:map, [total: :string, count: :string]}]
        )

      assert [:summary] in Types.reads(nodes, {:var, :batch}, component: &resolve/1)
    end

    test "with `presence: true`, a comparison with nil reads whether the field is there" do
      {nodes, []} =
        tested(~S"""
        <p :if={batch.summary != nil}>{batch.summary.total}</p>
        """)

      assert Types.reads(nodes, {:var, :batch}, component: &resolve/1) ==
               [[:summary], [:summary, :total]]

      assert Types.reads(nodes, {:var, :batch},
               component: &resolve/1,
               presence: true,
               sorted: false
             ) == [{:present, [:summary]}, [:summary, :total]]
    end

    test "with `sorted: false`, the paths are in the order of the template" do
      {nodes, []} =
        tested(~S|<p :if={batch.summary != nil}>{batch.summary.total} {batch.summary.count}</p>|)

      assert Types.reads(nodes, {:var, :batch}, component: &resolve/1, sorted: false) ==
               [[:summary], [:summary, :total], [:summary, :count]]
    end

    test "through a nested component's own reads" do
      ir = Pyro.Component.Info.ir(Pyro.TestApp.BatchRow)
      assert ir.prop_reads == %{batch: [[:name], [:recipe, :name]]}
      assert Pyro.Component.Info.reads(Pyro.TestApp.BatchRow, :batch) == ir.prop_reads.batch

      assert Pyro.Component.Info.reads(Pyro.TestApp.BatchList, :batches) == [
               [:id],
               [:label],
               [:name],
               [:recipe, :name]
             ]
    end
  end
end
