defmodule PyroManiac.AggregateTest do
  @moduledoc false
  # Grouped numbers (`PyroManiac.Aggregate`), the export of a read
  # (`PyroManiac.Export`) and the import of a create (`PyroManiac.Import`),
  # each through its generic action too.
  use ExUnit.Case, async: false

  doctest PyroManiac.Export, only: [csv: 1]
  doctest PyroManiac.Resource.Info, only: [read_rpc_actions: 1, import_rpc_action: 1]

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      allow_unregistered? true
    end
  end

  defmodule Stage do
    @moduledoc false
    use Ash.Type.Enum, values: [:brewing, :fermenting, :done]
  end

  defmodule Brewer do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.AggregateTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [PyroManiac.Resource]

    pyro_maniac do
      default_label :name
      expose :read
    end

    ets do
      private? true
    end

    attributes do
      uuid_primary_key :id
      attribute :name, :string, public?: true, allow_nil?: false
    end

    actions do
      defaults [:read, create: [:name]]
    end
  end

  defmodule Hop do
    @moduledoc false
    # An import that updates the hop of the same name (`import_upsert`).
    use Ash.Resource,
      domain: PyroManiac.AggregateTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [PyroManiac.Resource, AshTypescript.Resource]

    typescript do
      type_name("Hop")
    end

    resource do
      plural_name :hops
    end

    pyro_maniac do
      default_label :name
      expose :read
      expose :create, import?: true, import_upsert: :unique_name
    end

    ets do
      private? true
    end

    attributes do
      uuid_primary_key :id
      attribute :name, :string, public?: true, allow_nil?: false
      attribute :stock, :integer, public?: true, allow_nil?: false, default: 0
      attribute :origin, :string, public?: true
    end

    identities do
      identity :unique_name, [:name], pre_check_with: PyroManiac.AggregateTest.Domain
    end

    actions do
      defaults [:read]

      create :create do
        primary? true
        accept [:name, :stock, :origin]
      end
    end
  end

  defmodule Brew do
    @moduledoc false
    use Ash.Resource,
      domain: PyroManiac.AggregateTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [PyroManiac.Resource, AshTypescript.Resource]

    typescript do
      type_name("Brew")
    end

    pyro_maniac do
      default_label :number
      expose :read, loads: [:*, :brewer], aggregate?: true, export?: true
      expose :brewing, aggregate?: true
      expose :done
      expose :create, import?: true
    end

    ets do
      private? true
    end

    resource do
      plural_name :brews
    end

    attributes do
      uuid_primary_key :id
      attribute :number, :string, public?: true, allow_nil?: false
      attribute :stage, PyroManiac.AggregateTest.Stage, public?: true, allow_nil?: false
      attribute :volume, :decimal, public?: true
      attribute :hazy, :boolean, public?: true, allow_nil?: false, default: false
      attribute :brewed_on, :date, public?: true
    end

    relationships do
      belongs_to :brewer, PyroManiac.AggregateTest.Brewer, public?: true
    end

    actions do
      defaults [:read]

      read :brewing do
        filter expr(stage == :brewing)
      end

      read :done do
        filter expr(stage == :done)
      end

      create :create do
        primary? true
        accept [:number, :stage, :volume, :hazy, :brewer_id]
        validate string_length(:number, min: 3)
      end

      create :seed do
        accept [:number, :stage, :volume, :brewed_on]
      end
    end
  end

  alias PyroManiac.{Aggregate, Export, Import}

  setup do
    ana = Ash.create!(Brewer, %{name: "Ana"})
    ben = Ash.create!(Brewer, %{name: "Ben"})

    for {number, stage, volume, brewer} <- [
          {"B-1", :brewing, "100", ana},
          {"B-2", :brewing, "50.5", ben},
          {"B-3", :done, "200", ana},
          {"B-4", :done, nil, nil}
        ] do
      Ash.create!(Brew, %{
        number: number,
        stage: stage,
        volume: volume,
        brewer_id: brewer && brewer.id
      })
    end

    on_exit(fn ->
      for r <- [Brew, Brewer], record <- Ash.read!(r), do: Ash.destroy!(record, action: :destroy)
    end)

    %{ana: ana, ben: ben}
  end

  defp value(points, measure, row \\ nil, column \\ nil) do
    Enum.find_value(points, fn p ->
      if p.measure == measure and p.row == row and p.column == column, do: {:ok, p.value}
    end)
    |> case do
      {:ok, v} -> v
      nil -> flunk("no point #{inspect({measure, row, column})} in #{inspect(points)}")
    end
  end

  test "a count and a sum over the whole read, and over a filter" do
    {:ok, points} =
      Aggregate.run(Brew, :read, [
        %{name: "n", kind: "count"},
        %{name: "v", kind: "sum", field: "volume"}
      ])

    assert value(points, "n") == 4.0
    assert value(points, "v") == 350.5

    {:ok, points} =
      Aggregate.run(Brew, :read, [%{name: "n", kind: :count}],
        filter: %{"stage" => %{"eq" => "brewing"}}
      )

    assert value(points, "n") == 2.0
  end

  test "grouped by an enum: a value per stage, in the enum's order, and the total" do
    {:ok, points} =
      Aggregate.run(Brew, :read, [%{name: "v", kind: "sum", field: "volume", rows: "stage"}])

    assert Enum.map(points, & &1.row) == ["brewing", "fermenting", "done", nil]
    assert Enum.map(points, & &1.row_label) == ["Brewing", "Fermenting", "Done", nil]
    assert value(points, "v", "brewing") == 150.5
    assert value(points, "v", "fermenting") == nil
    assert value(points, "v", "done") == 200.0
    assert value(points, "v") == 350.5
  end

  test "a pivot: a belongs_to by an enum, with the totals of rows and columns", %{ana: ana} do
    {:ok, points} =
      Aggregate.run(Brew, :read, [
        %{name: "n", kind: "count", rows: "brewer", columns: "stage"}
      ])

    assert value(points, "n", to_string(ana.id), "brewing") == 1.0
    assert value(points, "n", to_string(ana.id), "done") == 1.0
    assert value(points, "n", to_string(ana.id)) == 2.0
    # No brewer: the nil group.
    assert value(points, "n", "", "done") == 1.0
    assert value(points, "n", nil, "brewing") == 2.0
    assert value(points, "n") == 4.0

    labels = points |> Enum.map(& &1.row_label) |> Enum.uniq()
    assert labels == ["Ana", "Ben", "None", nil]
  end

  test "a boolean groups by yes and no; a field outside the surface is refused" do
    {:ok, points} = Aggregate.run(Brew, :read, [%{name: "n", kind: "count", rows: "hazy"}])
    assert value(points, "n", "false") == 4.0
    assert value(points, "n", "true") == 0.0

    assert {:error, message} = Aggregate.run(Brew, :read, [%{name: "x", kind: "sum"}])
    assert message =~ "needs a field"

    assert {:error, message} =
             Aggregate.run(Brew, :read, [%{name: "x", kind: "count", rows: "number"}])

    assert message =~ "cannot group"

    assert {:error, message} = Aggregate.run(Brew, :read, [%{name: "x", kind: "median"}])
    assert message =~ "is not a measure"
  end

  test "grouped by the weeks of a date: the last periods up to this one, and their total" do
    today = Date.utc_today()
    monday = Date.beginning_of_week(today, :monday)

    for {number, day} <- [
          {"W-1", today},
          {"W-2", Date.add(monday, -3)},
          {"W-3", Date.add(monday, -60)}
        ] do
      Ash.create!(Brew, %{number: number, stage: :done, volume: "10", brewed_on: day},
        action: :seed
      )
    end

    {:ok, points} =
      Aggregate.run(Brew, :read, [
        %{name: "n", kind: "count", rows: "brewed_on", period: "week", periods: 3}
      ])

    weeks = for i <- [-14, -7, 0], do: Date.to_iso8601(Date.add(monday, i))
    assert Enum.map(points, & &1.row) == weeks ++ [nil]
    assert value(points, "n", Enum.at(weeks, 2)) == 1.0
    assert value(points, "n", Enum.at(weeks, 1)) == 1.0
    assert value(points, "n", Enum.at(weeks, 0)) == 0.0
    # The total counts the three weeks only.
    assert value(points, "n") == 2.0

    assert Aggregate.period_starts(~D[2026-03-15], :month, 3) ==
             [~D[2026-01-01], ~D[2026-02-01], ~D[2026-03-01]]

    assert {:error, message} =
             Aggregate.run(Brew, :read, [
               %{name: "n", kind: "count", rows: "stage", period: "week"}
             ])

    assert message =~ "not a date"
  end

  test "a measure's own filter: a facet count" do
    {:ok, points} =
      Aggregate.run(Brew, :read, [
        %{name: "brewing", kind: "count", filter: %{"stage" => %{"eq" => "brewing"}}},
        %{name: "all", kind: "count"}
      ])

    assert value(points, "brewing") == 2.0
    assert value(points, "all") == 4.0
  end

  test "aggregates and exports are generated for the reads that opt in" do
    assert Ash.Resource.Info.action(Brew, :pyro_maniac_aggregate_read)
    assert Ash.Resource.Info.action(Brew, :pyro_maniac_export_read)
    assert Ash.Resource.Info.action(Brew, :pyro_maniac_aggregate_brewing)
    refute Ash.Resource.Info.action(Brew, :pyro_maniac_export_brewing)
    refute Ash.Resource.Info.action(Brew, :pyro_maniac_aggregate_done)
    refute Ash.Resource.Info.action(Brew, :pyro_maniac_export_done)
  end

  # A verifier: its error is a compile warning.
  test "`aggregate?` and `export?` are only for read actions" do
    output =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        defmodule AggregateCreate do
          use Ash.Resource,
            domain: PyroManiac.AggregateTest.Domain,
            data_layer: Ash.DataLayer.Ets,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label :name
            expose :create, export?: true
          end

          attributes do
            uuid_primary_key :id
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read, create: [:name]]
          end
        end
      end)

    assert output =~
             "action :create is a :create action, but `export?` is only for read actions"
  end

  test "a measure of another read that opts in, in the same call" do
    {:ok, points} =
      Aggregate.run(Brew, :read, [
        %{name: "value", kind: "count"},
        %{name: "previous", kind: "count", read: "brewing"}
      ])

    assert value(points, "value") == 4.0
    assert value(points, "previous") == 2.0

    assert {:error, message} =
             Aggregate.run(Brew, :read, [%{name: "x", kind: "count", read: "done"}])

    assert message =~ "`done` is not a read of"
  end

  test "the generic action of the aggregates takes the client's names" do
    {:ok, %{points: points}} =
      Brew
      |> Ash.ActionInput.for_action(:pyro_maniac_aggregate_read, %{
        filter: %{"stage" => %{"in" => ["brewing", "done"]}},
        measures: [%{name: "v", kind: "max", field: "volume"}]
      })
      |> Ash.run_action()

    assert value(points, "v") == 200.0
  end

  test "an export as CSV, sorted, with a relationship's label" do
    {:ok, file} =
      Export.run(
        Brew,
        :read,
        [
          %{field: "number", label: "Batch"},
          %{field: "brewer", label: "Brewer"},
          %{field: "volume", label: "Volume"}
        ],
        "csv",
        sort: "-number",
        filter: %{"stage" => %{"eq" => "done"}}
      )

    assert file.filename == "brews.csv"
    assert file.content_type == "text/csv"
    assert file.data == "﻿Batch,Brewer,Volume\r\nB-4,,\r\nB-3,Ana,200\r\n"
  end

  test "an export as XLSX is a zip with the sheet; the generic action gives it in Base64" do
    {:ok, %{data: data, filename: "brews.xlsx"}} =
      Brew
      |> Ash.ActionInput.for_action(:pyro_maniac_export_read, %{
        format: "xlsx",
        sort: "number",
        columns: [%{field: "number", label: "Batch"}, %{field: "volume", label: "Volume"}]
      })
      |> Ash.run_action()

    {:ok, files} = :zip.unzip(Base.decode64!(data), [:memory])
    {_, sheet} = Enum.find(files, fn {name, _} -> name == ~c"xl/worksheets/sheet1.xml" end)
    assert sheet =~ ~s(<c r="A1" t="inlineStr"><is><t xml:space="preserve">Batch</t></is></c>)
    assert sheet =~ ~s(<c r="B2"><v>100</v></c>)
    assert Export.column_name(27) == "AB"

    assert {:error, message} = Export.run(Brew, :read, [%{field: "nope", label: "x"}], "csv")
    assert message =~ "is not a field"
  end

  test "an export of selected rows: only those, at once" do
    ids = Brew |> Ash.read!() |> Enum.filter(&(&1.number in ["B-1", "B-3"])) |> Enum.map(& &1.id)

    {:ok, %{queued: false, data: data}} =
      Brew
      |> Ash.ActionInput.for_action(:pyro_maniac_export_read, %{
        format: "csv",
        sort: "number",
        ids: ids,
        columns: [%{field: "number", label: "Batch"}]
      })
      |> Ash.run_action()

    assert Base.decode64!(data) == "﻿Batch\r\nB-1\r\nB-3\r\n"
  end

  test "an import reads the first sheet of an XLSX on the server" do
    file = Export.xlsx([["Number", "Stage"], ["B-20", "done"]])

    {:ok, %{cells: [["Number", "Stage"], ["B-20", "done"]], total: 1}} =
      Brew
      |> Ash.ActionInput.for_action(:pyro_maniac_import_create, %{
        mode: "read",
        file: Base.encode64(file)
      })
      |> Ash.run_action()

    assert {:error, error} =
             Brew
             |> Ash.ActionInput.for_action(:pyro_maniac_import_create, %{
               mode: "read",
               file: "eA=="
             })
             |> Ash.run_action()

    assert Exception.message(error) =~ "not an XLSX workbook"
  end

  test "an import: a preview reports each row's errors, a run creates the others" do
    rows = [
      %{"number" => "B-10", "stage" => "brewing", "volume" => "20"},
      %{"number" => "B", "stage" => "done"},
      %{"Number" => "B-11", "stage" => "nope"},
      %{"number" => "B-12", "stage" => "done", "unknown" => "x", "volume" => ""}
    ]

    {:ok, preview} = Import.run(Brew, :create, rows, "preview")
    assert preview.total == 4
    assert preview.ok == 2
    assert [%{row: 2, message: "number:" <> _}, %{row: 3}] = preview.errors
    assert length(Ash.read!(Brew)) == 4

    {:ok, %{total: 4, ok: 2, errors: [_, _]}} =
      Brew
      |> Ash.ActionInput.for_action(:pyro_maniac_import_create, %{rows: rows, mode: "run"})
      |> Ash.run_action()

    numbers = Brew |> Ash.read!() |> Enum.map(& &1.number) |> Enum.sort()
    assert "B-10" in numbers and "B-12" in numbers
    assert length(numbers) == 6
  end

  test "an import with `import_upsert` updates the record of a row's identity when asked" do
    galaxy = Ash.create!(Hop, %{name: "Galaxy", stock: 5, origin: "AUS"})

    # Without `upsert`, an import only creates: the existing record stays.
    {:ok, %{total: 1}} =
      Hop
      |> Ash.ActionInput.for_action(:pyro_maniac_import_create, %{
        rows: [%{"name" => "Galaxy", "stock" => "12"}],
        mode: "run"
      })
      |> Ash.run_action()

    assert Ash.get!(Hop, galaxy.id).stock == 5

    Ash.create!(Hop, %{name: "Citra", stock: 5, origin: "USA"})

    rows = [
      %{"name" => "Citra", "stock" => "12"},
      %{"name" => "Mosaic", "stock" => "3", "origin" => "USA"}
    ]

    assert {:ok, %{total: 2, ok: 2, errors: []}} =
             Hop
             |> Ash.ActionInput.for_action(:pyro_maniac_import_create, %{
               rows: rows,
               mode: "run",
               upsert: true
             })
             |> Ash.run_action()

    hops = Hop |> Ash.read!() |> Map.new(&{&1.name, {&1.stock, &1.origin}})
    # The row's columns change; the others (`origin`) stay.
    assert Map.take(hops, ["Citra", "Mosaic"]) == %{
             "Citra" => {12, "USA"},
             "Mosaic" => {3, "USA"}
           }
  end

  test "the server refuses an upsert that the `expose` does not allow" do
    assert {:error, error} =
             Brew
             |> Ash.ActionInput.for_action(:pyro_maniac_import_create, %{
               rows: [%{"number" => "B-30", "stage" => "done"}],
               mode: "run",
               upsert: true
             })
             |> Ash.run_action()

    assert Exception.message(error) =~ "this import only creates records"
    refute Enum.any?(Ash.read!(Brew), &(&1.number == "B-30"))
  end

  # A verifier: its error is a compile warning.
  test "`import_upsert` names an identity whose keys the create takes" do
    output =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        defmodule BadUpsert do
          @moduledoc false
          use Ash.Resource,
            domain: PyroManiac.AggregateTest.Domain,
            data_layer: Ash.DataLayer.Ets,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label :name
            expose :create, import?: true, import_upsert: :nope
          end

          attributes do
            uuid_primary_key :id
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read, create: [:name]]
          end
        end
      end)

    assert output =~ ":nope is not an identity of"
  end

  # A verifier: its error is a compile warning.
  test "`input` names a public attribute or argument" do
    output =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        defmodule BadInput do
          @moduledoc false
          use Ash.Resource,
            domain: PyroManiac.AggregateTest.Domain,
            data_layer: Ash.DataLayer.Ets,
            extensions: [PyroManiac.Resource]

          pyro_maniac do
            default_label :name
            input(:nope, :select)
          end

          attributes do
            uuid_primary_key :id
            attribute :name, :string, public?: true
          end

          actions do
            defaults [:read, create: [:name]]
          end
        end
      end)

    assert output =~ "`input :nope` names no public attribute or argument"
  end
end
