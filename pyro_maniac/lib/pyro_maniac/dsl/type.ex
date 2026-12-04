defmodule PyroManiac.Dsl.Type do
  @moduledoc false

  @default_decorations [:neutral, :info, :success, :warning, :danger]
  @decorations Application.compile_env(:pyro_maniac, :decorations, @default_decorations)

  @doc """
  The decorations: the meanings that a value can have. Each renderer maps
  each one to its own style. The default set is
  `[:neutral, :info, :success, :warning, :danger]`; an application sets its
  own list (at compile time):

      config :pyro_maniac, decorations: [:neutral, :info, :success, :warning, :danger, :muted]
  """
  def decorations, do: @decorations

  @doc "The default decorations."
  def default_decorations, do: @default_decorations

  @orientations [:horizontal, :vertical]

  @doc """
  The axis of a layout: `:horizontal` (left to right) or `:vertical` (top
  to bottom). A preference: a renderer may fall back to `:vertical` when a
  horizontal layout has no room.
  """
  def orientation, do: {:one_of, @orientations}
end
