defmodule Pyro.Component.Info do
  @moduledoc """
  Reads a compiled component.

  The accessors of what template extensions fill (`list_value/2`,
  `navigation/1`, `lanes/1`, `ranges/1`, `measures/1`, `reads/2`) take the
  component's module, or its `%Pyro.IR.Component{}` (such as one read from
  a manifest, `Pyro.Manifest`), so an extension asks the same question of
  both: "does this component declare `list_value :filter`?"

      Pyro.Component.Info.list_value(Pyro.Components.FilterBar, :filter)
      #=> %Pyro.IR.ListValue{name: :filter, ...}
  """

  alias Pyro.IR
  alias Spark.Dsl.Extension

  @doc "Returns the `%Pyro.IR.Component{}` of a component."
  def ir(%IR.Component{} = ir), do: ir
  def ir(module), do: Extension.get_persisted(module, :pyro_ir)

  @doc "Returns the path of a component's design file."
  def design(module), do: Extension.get_persisted(module, :pyro_design)

  @doc "The app module of an app component (`Pyro.App`), or nil."
  def app(%IR.Component{app: app}), do: app
  def app(module), do: Extension.get_persisted(module, :pyro_app)

  @doc "The route of a page (`route \"/batches/:id\"`), or nil for a component that is not one."
  def route(component), do: ir(component).route

  @doc "The params of a page's route, `[:id]`."
  def route_params(component), do: ir(component).route_params

  @doc "The title of a page, or nil."
  def title(component), do: ir(component).title

  @doc "The list values of a component (`list_value`): `[%Pyro.IR.ListValue{}]`."
  def list_values(component), do: ir(component).list_values

  @doc "The list value `name` of a component (`list_value :filter`), or nil."
  def list_value(component, name), do: Enum.find(list_values(component), &(&1.name == name))

  @doc "The navigation of a component (`navigation`): `%Pyro.IR.Navigation{}`, or nil."
  def navigation(component), do: ir(component).navigation

  @doc "The lanes of a component (`lanes`): `[%Pyro.IR.Lanes{}]`."
  def lanes(component), do: ir(component).lanes

  @doc "The date ranges of a component (`range`): `[%Pyro.IR.Range{}]`."
  def ranges(component), do: ir(component).ranges

  @doc """
  How a component edits a record in place (`editable`): a
  `%Pyro.IR.Editable{}`, or nil.
  """
  def editable(component), do: ir(component).editable

  @doc "The measures of a component (`measure`): `[%Pyro.IR.Measure{}]`."
  def measures(component), do: ir(component).measures

  @doc "The collections of a component (`collection`): `[%Pyro.IR.Collection{}]`."
  def collections(component), do: ir(component).collections

  @doc """
  The fields that a component reads of its prop `prop` (a map, or a list
  of maps), through the components it passes it to: paths of field names,
  such as `[[:recipe, :name], [:stage]]`. A prop that is not a map has none.
  """
  def reads(component, prop), do: Map.get(ir(component).prop_reads, prop, [])
end
