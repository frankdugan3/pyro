defmodule Pyro.Components.DeclarationsTest do
  # The declarations that template extensions fill (`list_value`,
  # `navigation`, `range`) name the props and events that hold and change
  # each value. pyro_maniac binds them by these names, so a change of one is
  # a change of the API.
  use ExUnit.Case, async: true

  alias Pyro.Component.Info
  alias Pyro.Components.{Calendar, CommandItem, CommandPalette, DataTable, FilterBar, Gantt}
  alias Pyro.IR

  defp event(component, name), do: Enum.find(Info.ir(component).events, &(&1.name == name))
  defp prop(component, name), do: Enum.find(Info.ir(component).props, &(&1.name == name))

  test "FilterBar's filter is its value, which change sends" do
    assert %IR.ListValue{prop: :value, event: :change, fields: []} =
             filter = Info.list_value(FilterBar, :filter)

    assert :chip_remove in filter.events
    assert :quick_select in filter.events
    assert prop(FilterBar, :value)
    assert Keyword.keys(event(FilterBar, :change).detail) == [:value]
  end

  test "DataTable's hidden columns are a value, which columns_change sends" do
    assert %IR.ListValue{prop: :hidden_columns, event: :columns_change} =
             Info.list_value(DataTable, :columns)

    assert Keyword.keys(event(DataTable, :columns_change).detail) == [:ids, :hidden]
  end

  test "Calendar's range is a prop and an event, as Gantt's" do
    assert [%IR.Range{name: :range, event: :range, period: :period}] = Info.ranges(Calendar)
    assert [%IR.Range{name: :range, event: :range, period: :zoom}] = Info.ranges(Gantt)

    assert Keyword.keys(event(Calendar, :range).detail) ==
             Keyword.keys(event(Gantt, :range).detail)
  end

  test "a CommandItem navigates by its own run, not the palette" do
    assert %IR.Navigation{event: :run, prop: nil} = Info.navigation(CommandItem)
    assert Info.navigation(CommandPalette) == nil
    assert Keyword.keys(event(CommandItem, :run).detail) == [:id]
  end

  test "Textarea's rows has no default, so an unset rows renders no attribute" do
    assert prop(Pyro.Components.Textarea, :rows).default == nil
  end
end
